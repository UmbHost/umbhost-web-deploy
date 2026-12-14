## UmbHost Web Deploy
Automatically deploy your projects to UmbHost.net with Web Deploy using this GitHub action. 

This action utilizes Microsoft’s own `Web Deploy 3.0+` executable, which you can read everything about [here](https://docs.microsoft.com/en-us/aspnet/web-forms/overview/deployment/web-deployment-in-the-enterprise/deploying-web-packages). Further documentation of the rules and parameters can also be seen [here](https://docs.microsoft.com/en-us/previous-versions/windows/it-pro/windows-server-2008-r2-and-2008/dd568992(v=ws.10)).

---

### Example
Place the following in your action `/.github/workflows/main.yml`
```yml
      - name: Deploy to UmbHost
        uses: UmbHost/umbhost-web-deploy@v2.0.0
        with:
          website-name: ${{ secrets.WEBSITE_NAME }}
          server-computer-name: ${{ secrets.SERVER_COMPUTER_NAME }}
          server-username: ${{ secrets.USERNAME }}
          server-password: ${{ secrets.PASSWORD }}
          source-path: '_build'
          source-fileName: Umbraco.Web.zip
```

---

### Requirements
- Access to the SolidCP account for the hosting package, to download the WebDeploy publishing profile.

---

### Setup
1. Locate the repository you want to automate UmbHost web deployment in.
2. Select the `Actions` tab.
3. Select `Set up a workflow yourself`.
4. Copy paste one of the [examples](#common-examples) into your .yml workflow file and commit the file.
5. All the examples takes advantage of `Secrets`, so make sure you have added the required secrets to your repository. Instructions on this can be found in the [settings](#settings) section.
6. Once you have added your secrets, your new workflow should be running on every push to the branch.

---

### Settings
These settings can be either be added directly to your .yml config file or referenced from your GitHub repository `Secrets`. I strongly recommend storing any private values like `server-username` and `server-password` in `Secrets`, regardless of if the repository is private or not.

To add a secret to your repository go to the `Settings` tab, followed by `Secrets`. Here you can add your secrets and reference to them in your .yml file.

You can find the access credentials for WebDeploy by accessing your `SolidCP account` -> `Web Sites` -> `WEBSITENAME` -> `Web Publishing` -> if you have previously set a password click `Download Publishing Profile for this web site` and open the downloaded file with Notepad, if you have not previously set a password or you cannot see the `Download Publishing Profile for this web site` button, enter a `Password` and `Confirmation password` and then click `Enable`, and then you will be able to click the `Download Publishing Profile for this web site` button

| Setting | Required | Example | Default Value | Description |
|-|-|-|-|-|
| `website-name`          | Yes | `example.com` | | Website name as found in SolidCP |
| `server-computer-name`  | Yes | `https://webdeploy.umbhost.net:8172` or `https://webdeploy.us.umbhost.net:8172` | | Computer name, including the port|
| `server-username`       | Yes | `username`        | | Your UmbHost Web Publishing username |
| `server-password`       | Yes | `password`        | | Your UmbHost Web Publishing password |
| `source-fileName`       | Yes | `MySite.Web.zip`        | `Umbraco.Web.zip` | The name of the file to be deployed |
| `source-paramFile`       | No | `MySite.Web.SetParameters.xml`        | `""` (none) | The location of the SetParameters.xml file |
| `source-path`       | No | `_build`        | `_build`  | The source directory for payload |
| `stop-app-pool`     | No | `false`         | `true`    | Stop the application pool while deploying. With `false`, the site is taken offline with `app_offline.htm` instead, which does not wait for the pool to stop |
| `batch-size-mb`     | No | `5`             | `0`       | Deploy in batches of at most this many megabytes (uncompressed), so no single request runs for long. `0` deploys in one go |
| `verbose`           | No | `true`          | `false`   | Log Web Deploy's detailed output |

### Deploying through Cloudflare
A proxy such as Cloudflare in front of the Web Deploy server can cut off a request that runs too long. To keep every request short:

```yml
          stop-app-pool: false
          batch-size-mb: 5
```

The site is taken offline with `app_offline.htm`, the package is sent in batches, then a final sync sends the files in the site's root, such as `web.config`, and anything left. The site comes back online when `app_offline.htm` is deleted at the end. Every Web Deploy call is logged with how long it took.

### Upgrading from v1
v2 checks the server's certificate, so `server-computer-name` must be:
- `https`, and
- the server's own `webdeploy` name, exactly as in your publishing profile, for example `https://webdeploy.umbhost.net:8172`.

An IP address or any other name will be refused, because the certificate does not cover it. Nothing else changes.

### If a deployment fails
The site's application pool is stopped before deploying, and started again once the deployment succeeds. If the deployment does not finish, the site stays stopped, because it could be a mix of old and new files. Re-run the deployment.

With `stop-app-pool: false` or `batch-size-mb`, the site is offline through `app_offline.htm` instead, and it stays offline the same way until a deployment finishes.

To go back to the previous version, re-run the workflow of the last commit that worked.

The website name, username and password cannot contain a single or double quote.

---

# Common examples
#### Build and publish .NET 5+ (Umbraco 10 and later)

`dotnet publish` builds the Web Deploy package. Point `ProjectPath` at your website's `.csproj`: the package is named after the project, so `MySite.Web.csproj` produces `MySite.Web.zip`.

```yml
name: Build, publish and deploy project to UmbHost

on:
  push:
    branches: [ main ]

env:
  ProjectPath: src/MySite.Web/MySite.Web.csproj
  PackageName: MySite.Web.zip

jobs:
  deploy:
    runs-on: windows-latest

    steps:
      - name: Checkout
        uses: actions/checkout@v7

      - name: Setup .NET
        uses: actions/setup-dotnet@v6
        with:
          dotnet-version: '10.0.x'

      - name: Publish Web Deploy package
        run: dotnet publish ${{ env.ProjectPath }} --configuration Release -p:WebPublishMethod=Package -p:PackageLocation=${{ github.workspace }}/_build

      - name: Deploy to UmbHost
        uses: UmbHost/umbhost-web-deploy@v2.0.0
        with:
          website-name: ${{ secrets.WEBSITE_NAME }}
          server-computer-name: ${{ secrets.SERVER_COMPUTER_NAME }}
          server-username: ${{ secrets.USERNAME }}
          server-password: ${{ secrets.PASSWORD }}
          source-path: '_build'
          source-fileName: ${{ env.PackageName }}
```

Set `dotnet-version` to the version your project targets, for example `'8.0.x'` for Umbraco 13.

#### Build and publish .NET Framework (Umbraco 8 and earlier)

.NET Framework web projects can only be packaged by Visual Studio's MSBuild, not `dotnet`, so this example sets up `msbuild` and `nuget`.

```yml
name: Build, publish and deploy project to UmbHost

on:
  push:
    branches: [ main ]

env:
  SolutionPath: MySite.sln
  PackageName: MySite.Web.zip

jobs:
  deploy:
    runs-on: windows-latest

    steps:
      - name: Checkout
        uses: actions/checkout@v7

      - name: Setup MSBuild
        uses: microsoft/setup-msbuild@v3

      - name: Setup NuGet
        uses: NuGet/setup-nuget@v4

      - name: Restore packages
        run: nuget restore ${{ env.SolutionPath }}

      - name: Build Web Deploy package
        run: msbuild ${{ env.SolutionPath }} -nologo -p:Configuration=Release -p:DeployOnBuild=true -p:WebPublishMethod=Package -p:PackageAsSingleFile=true -p:SkipInvalidConfigurations=true -p:IncludeSetAclProviderOnDestination=False -p:AutoParameterizationWebConfigConnectionStrings=False -p:PackageLocation=${{ github.workspace }}/_build

      - name: Deploy to UmbHost
        uses: UmbHost/umbhost-web-deploy@v2.0.0
        with:
          website-name: ${{ secrets.WEBSITE_NAME }}
          server-computer-name: ${{ secrets.SERVER_COMPUTER_NAME }}
          server-username: ${{ secrets.USERNAME }}
          server-password: ${{ secrets.PASSWORD }}
          source-path: '_build'
          source-fileName: ${{ env.PackageName }}
```
