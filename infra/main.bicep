// Orders API on Azure App Service (Linux): plan, web app with a staging slot, Log Analytics,
// Application Insights and an alert on HTTP 5xx. Deployed into an existing resource group by deploy-infra.yml.
// The resource group, the pipeline identity and every role assignment are created outside this
// template, by a bootstrap run once by an Owner.

targetScope = 'resourceGroup'

@description('Region of the resources; defaults to the resource group\'s.')
param location string = resourceGroup().location

@description('Prefix of every resource name; a hash of the resource group id makes them unique.')
@minLength(2)
@maxLength(12)
param baseName string = 'orders'

@description('App Service plan SKU: it must support deployment slots.')
param planSku string = 'P0v3'

@description('Python version of the web app (linuxFxVersion).')
param pythonVersion string = '3.13'

@description('Days Log Analytics keeps the logs.')
param logRetentionDays int = 30

@description('Name of the deployment slot the pipeline deploys to before the swap.')
param stagingSlotName string = 'staging'

@description('End of the alert rule\'s name. A new one starts a new rule, with no alert history.')
@minLength(1)
@maxLength(20)
param alertRunSuffix string

@description('The alert fires above this many HTTP 5xx responses in the last 5 minutes.')
@minValue(0)
param alertHttp5xxThreshold int = 5

var suffix = uniqueString(resourceGroup().id)
var appName = '${baseName}-${suffix}'

resource logs 'Microsoft.OperationalInsights/workspaces@2025-02-01' = {
  name: 'log-${appName}'
  location: location
  properties: {
    sku: { name: 'PerGB2018' }
    retentionInDays: logRetentionDays
  }
}

resource insights 'Microsoft.Insights/components@2020-02-02' = {
  name: 'appi-${appName}'
  location: location
  kind: 'web'
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: logs.id
  }
}

resource plan 'Microsoft.Web/serverfarms@2024-11-01' = {
  name: 'asp-${appName}'
  location: location
  kind: 'linux'
  sku: { name: planSku }
  properties: {
    reserved: true
  }
}

// Production and staging share these settings, none slot-sticky: the build's version
// (orders_api/build_info.json) travels inside the package, so it swaps with the code.
var siteConfig = {
  linuxFxVersion: 'PYTHON|${pythonVersion}'
  appCommandLine: 'sh startup.sh'
  alwaysOn: true
  ftpsState: 'Disabled'
  minTlsVersion: '1.2'
  healthCheckPath: '/health'
  appSettings: [
    // The package is built in CI with its dependencies: no build on App Service.
    { name: 'SCM_DO_BUILD_DURING_DEPLOYMENT', value: 'false' }
    { name: 'ENABLE_ORYX_BUILD', value: 'false' }
    { name: 'APPLICATIONINSIGHTS_CONNECTION_STRING', value: insights.properties.ConnectionString }
  ]
}

resource app 'Microsoft.Web/sites@2024-11-01' = {
  name: appName
  location: location
  kind: 'app,linux'
  identity: { type: 'SystemAssigned' }
  properties: {
    serverFarmId: plan.id
    httpsOnly: true
    siteConfig: siteConfig
  }
}

resource staging 'Microsoft.Web/sites/slots@2024-11-01' = {
  parent: app
  name: stagingSlotName
  location: location
  kind: 'app,linux'
  identity: { type: 'SystemAssigned' }
  properties: {
    serverFarmId: plan.id
    httpsOnly: true
    siteConfig: siteConfig
  }
}

// Basic authentication off (FTP and SCM): deployments use Microsoft Entra tokens.
resource appFtp 'Microsoft.Web/sites/basicPublishingCredentialsPolicies@2024-11-01' = {
  parent: app
  name: 'ftp'
  properties: { allow: false }
}

resource appScm 'Microsoft.Web/sites/basicPublishingCredentialsPolicies@2024-11-01' = {
  parent: app
  name: 'scm'
  properties: { allow: false }
}

resource stagingFtp 'Microsoft.Web/sites/slots/basicPublishingCredentialsPolicies@2024-11-01' = {
  parent: staging
  name: 'ftp'
  properties: { allow: false }
}

resource stagingScm 'Microsoft.Web/sites/slots/basicPublishingCredentialsPolicies@2024-11-01' = {
  parent: staging
  name: 'scm'
  properties: { allow: false }
}

resource appDiagnostics 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'to-log-analytics'
  scope: app
  properties: {
    workspaceId: logs.id
    logs: [
      { category: 'AppServiceHTTPLogs', enabled: true }
      { category: 'AppServiceConsoleLogs', enabled: true }
      { category: 'AppServiceAppLogs', enabled: true }
      { category: 'AppServicePlatformLogs', enabled: true }
    ]
    metrics: [
      { category: 'AllMetrics', enabled: true }
    ]
  }
}

// Production only (the staging slot has its own metrics). Checked every minute over a sliding 5
// minutes, so it fires within a minute of crossing the threshold; it resolves by itself after
// 3 checks in a row below it.
resource http5xxAlert 'Microsoft.Insights/metricAlerts@2018-03-01' = {
  name: '${baseName}-http-5xx-${alertRunSuffix}'
  location: 'global'
  properties: {
    description: 'Orders API: production answers requests with HTTP 5xx.'
    severity: 1
    enabled: true
    autoMitigate: true
    scopes: [app.id]
    evaluationFrequency: 'PT1M'
    windowSize: 'PT5M'
    criteria: {
      'odata.type': 'Microsoft.Azure.Monitor.SingleResourceMultipleMetricCriteria'
      allOf: [
        {
          criterionType: 'StaticThresholdCriterion'
          name: 'http-5xx'
          metricNamespace: 'Microsoft.Web/sites'
          metricName: 'Http5xx'
          operator: 'GreaterThan'
          threshold: alertHttp5xxThreshold
          timeAggregation: 'Total'
        }
      ]
    }
  }
}

// Names only: no keys, connection strings or ids in the outputs.
output webAppName string = app.name
output stagingSlotName string = staging.name
output applicationInsightsName string = insights.name
output logAnalyticsWorkspaceName string = logs.name
output alertRuleName string = http5xxAlert.name
