# app/

The content of the sample workload: a static site served by the Azure Static Web App that [modules/static-web-app](../modules/static-web-app/) creates.

| File | Purpose |
|------|---------|
| `index.html` | Home page |
| `404.html` | Shown for any path that does not exist |
| `styles.css` | Styles, kept out of the HTML so the CSP needs no `unsafe-inline` |
| `staticwebapp.config.json` | Security headers and the 404 rewrite, applied by Azure on every response |

## How it gets deployed

The `deploy site` job in [terraform-environment.yml](../.github/workflows/terraform-environment.yml) runs on every push to `main` after the Terraform jobs, first for dev and then, once dev passed its smoke test, for prod (each environment has its own app). It logs in to Azure with OIDC, reads the app's deployment token with `az staticwebapp secrets list`, masks it in the log, and uploads this folder with the `Azure/static-web-apps-deploy` action. There is no build step (`skip_app_build: true`), so what you see here is exactly what is served.

A content-only change (for example editing `index.html`) does not need a Terraform plan: the Terraform jobs report no changes and the site job still uploads the new files.

## Try it locally

Any static file server works, for example:

```bash
python3 -m http.server --directory app 8080
# open http://localhost:8080
```

The headers in `staticwebapp.config.json` are only applied by Azure (or by the Static Web Apps CLI, `npx @azure/static-web-apps-cli start app`).

## Check the headers after a deploy

```bash
curl -sI https://<default host name> | grep -iE 'content-security|strict-transport|x-frame|x-content'
```

`terraform output static_web_app_url` prints the URL.
