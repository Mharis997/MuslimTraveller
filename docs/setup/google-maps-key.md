# Google Maps key setup (for Haris)

You will create one Google API key and give it to GitHub. GitHub then builds a test APK with the key inside. No Google Cloud experience needed; follow the steps in order.

## Read this first

0. **Make the repository private before adding the key:** GitHub, repo Settings, General, Danger Zone, **Change visibility**, **Private**. While the repo is public, anyone signed in to GitHub can download the APK from the workflow run, and the key is inside it. The workflow refuses to use the key while the repo is public: it builds without the key and shows a warning.
- The key is **embedded in the test APK**. Anyone who gets the APK can extract it. That is acceptable only for internal testing. Plan 3 moves the Google calls behind a server so the key no longer ships in the app.
- **Never paste the key into chat. Never commit it to the repo.** It goes only into the GitHub secret in step 7.
- The package and SHA-1 restriction (step 4) only stops casual reuse. The dev keystore and its SHA-1 are in the repo, and anyone holding the APK can forge the package and certificate headers, so the restriction is not real protection against abuse of the REST APIs. It also only matches APKs signed with this repo's dev keystore; a future Play release key needs its own SHA-1 added.
- The real limits are the **per-minute quotas** and the **budget alert** (step 6). A budget alert only sends an email; it does **not** stop spending. Do not skip step 6.

## Steps

1. **Create a project and enable billing.** Go to https://console.cloud.google.com, create a new project (name it e.g. `muslim-traveller`), then open Billing and link a billing account. Maps APIs will not work without billing.
2. **Enable three APIs.** In the console, open APIs & Services, then Library. Search for each and press **Enable**:
   - **Maps SDK for Android**
   - **Routes API** (service name `routes.googleapis.com`)
   - **Places API (New)** (not the plain "Places API")
3. **Create an API key.** Open the Google Maps Platform **Credentials** page (APIs & Services, then Credentials), press **Create credentials**, then **API key**. Do not copy it anywhere yet.
4. **Restrict it to the Android app.** Open the new key. Under *Application restrictions* choose **Android apps**, press **Add**, and enter:
   - Package name: `com.muslimtraveller.app`
   - SHA-1: `60:6E:29:E5:49:40:48:70:BC:BE:59:90:64:6E:9C:97:85:4C:FE:56`
5. **Restrict it to the three APIs.** On the same page, under *API restrictions* choose **Restrict key**, select **Maps SDK for Android**, **Routes API** and **Places API (New)**, then **Save**.
6. **Cap cost.**
   - Quotas: there is **no daily cap** for Routes API or Places API (New); Google only offers per-minute limits. In the Cloud Console open Google Maps Platform, then **Quotas** (or APIs & Services, the API, then Quotas & System Limits; menu names may differ slightly). Select the API, then for each of **Compute Routes**, **Text Search (New)** and **Nearby Search (New)** tick the per-minute quota, click **Edit**, enter a low value (for example 5 per minute) and **Submit request**.
   - Budget: open Billing, then **Budgets & alerts**, create a budget of about $10 with email alerts. This only emails you; it does not stop spending. The per-minute quotas plus this alert are your protection.
7. **Give the key to GitHub.** Copy the key from the Credentials page. In GitHub open the repo Mharis997/muslimtraveller, then Settings, Secrets and variables, Actions, **New repository secret**. Name: `MAPS_API_KEY`. Paste the key as the value and save.
8. **Build and install.** Open the repo's Actions tab, choose the **Android APK** workflow, and press **Run workflow** (or just push a commit). When it finishes, open the run and download **muslim-traveller-apk** from Artifacts (you must be signed in to GitHub; the download is a .zip containing `app-release.apk`; artifacts are kept for 2 days). Unzip it, send the APK to your phone and install it; Android will ask you to allow "install unknown apps" for the app you opened it from. If Play Protect warns about an unknown developer, tap "More details", then "Install anyway".

If the run shows a yellow warning "MAPS_API_KEY secret is empty", the secret is missing or misnamed; the app still builds but the map and search will not work.
