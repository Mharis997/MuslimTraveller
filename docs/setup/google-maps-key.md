# Google Maps key setup (for Haris)

You will create one Google API key and give it to GitHub. GitHub then builds a test APK with the key inside. No Google Cloud experience needed; follow the steps in order.

## Read this first

- The key is **embedded in the test APK**. Anyone who gets the APK can extract it. That is acceptable only for internal testing. Plan 3 moves the Google calls behind a server so the key no longer ships in the app.
- **Never paste the key into chat. Never commit it to the repo.** It goes only into the GitHub secret in step 7.
- If the key ever leaks, the damage is limited by the **quota cap and budget alert** (step 6). Do not skip step 6.
- The SHA-1 restriction (step 4) only matches APKs signed with this repo's dev keystore. Builds signed with any other key (for example a future Play release key) will be rejected by Google until you add that key's SHA-1.

## Steps

1. **Create a project and enable billing.** Go to https://console.cloud.google.com, create a new project (name it e.g. `muslim-traveller`), then open Billing and link a billing account. Maps APIs will not work without billing.
2. **Enable three APIs.** In the console, open APIs & Services, then Library. Search for each and press **Enable**:
   - **Maps SDK for Android**
   - **Routes API** (service name `routes.googleapis.com`)
   - **Places API (New)**
3. **Create an API key.** Open the Google Maps Platform **Credentials** page (APIs & Services, then Credentials), press **Create credentials**, then **API key**. Do not copy it anywhere yet.
4. **Restrict it to the Android app.** Open the new key. Under *Application restrictions* choose **Android apps**, press **Add**, and enter:
   - Package name: `com.muslimtraveller.app`
   - SHA-1: `60:6E:29:E5:49:40:48:70:BC:BE:59:90:64:6E:9C:97:85:4C:FE:56`
5. **Restrict it to the three APIs.** On the same page, under *API restrictions* choose **Restrict key**, select **Maps SDK for Android**, **Routes API** and **Places API (New)**, then **Save**.
6. **Cap cost.**
   - Quota: open APIs & Services, then Enabled APIs, click **Routes API**, then the **Quotas & System Limits** tab. Lower the daily request limit to a small number (a few hundred). Do the same for **Places API (New)**.
   - Budget: open Billing, then **Budgets & alerts**, create a budget of about $10 with email alerts.
7. **Give the key to GitHub.** Copy the key from the Credentials page. In GitHub open the repo Mharis997/MuslimTraveller, then Settings, Secrets and variables, Actions, **New repository secret**. Name: `MAPS_API_KEY`. Paste the key as the value and save.
8. **Build and install.** Open the repo's Actions tab, choose the **Android APK** workflow, and press **Run workflow** (or just push a commit). When it finishes, open the run and download **muslim-traveller-apk** from Artifacts (it is a zip containing `app-release.apk`). Send the APK to your phone and install it; Android will ask you to allow "install unknown apps" for the app you opened it from.

If the run shows a yellow warning "MAPS_API_KEY secret is empty", the secret is missing or misnamed; the app still builds but the map and search will not work.
