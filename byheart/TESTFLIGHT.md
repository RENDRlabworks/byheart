# Byheart on TestFlight

Use [Byheart TestFlight](https://github.com/RENDRlabworks/byheart/actions/workflows/byheart-testflight.yml) to build a native iPhone app on a GitHub-hosted Mac. The app and the Safari share extension use the same on-device library, and the widget shows the quotes the app leaves for it. The first build works without a production CloudKit schema. You need an active Apple Developer Program membership and iOS 18 or later.

## Register the app once

In [Apple Developer](https://developer.apple.com/account/resources/identifiers/list), select the right team. If these identifiers are already yours, check the existing settings before creating anything.

| Kind | Description | Identifier |
| --- | --- | --- |
| App Group | Byheart shared library | `group.com.rendrlabworks.byheart` |
| Explicit App ID | Byheart | `com.rendrlabworks.byheart` |
| Explicit App ID | Byheart Share | `com.rendrlabworks.byheart.share` |
| Explicit App ID | Byheart Widget | `com.rendrlabworks.byheart.widget` |

1. In Identifiers, use **+ → App Groups** to register the group.
2. Use **+ → App IDs → App** for each explicit ID. Enable **App Groups** on all three. Open each ID, use **Configure** or **Edit** beside App Groups, select the group above and save.
3. In [App Store Connect → Apps](https://appstoreconnect.apple.com/apps), select **+ → New App**. Choose iOS, a unique app name, your primary language, the main bundle ID and a unique SKU such as `byheart-ios-001`. Make just one app record. The extensions ship inside it. If Apple asks for agreements, the Account Holder must review those first.

These values follow [Config.xcconfig](Config.xcconfig). If an identifier belongs to another team, choose an available base ID before the first upload and update all matching registrations.

## Protect the signing key

1. In [GitHub → Settings → Environments](https://github.com/RENDRlabworks/byheart/settings/environments), create `byheart-testflight`. Set **Deployment branches and tags → Selected branches and tags** and add a **branch** rule for `main` only. Review who can change main and the release scripts. Consider a required reviewer if another trusted maintainer is available.
2. In [App Store Connect → Users and Access](https://appstoreconnect.apple.com/access/integrations/api), open **Integrations → App Store Connect API → Team Keys**. The Account Holder may need to request access first. Use a dedicated team key with permission to upload, manage provisioning and use Apple's cloud-managed distribution certificate. An Admin team key has broad access across apps. Use that level only if you accept that scope. Keep the downloaded key in secure storage. Apple allows one download.
3. Add these four **environment secrets** to the protected GitHub environment. Never put a key in source files, issue comments, chat or workflow inputs. Revoke a compromised key in App Store Connect.

| Environment secret | Value |
| --- | --- |
| `APPLE_TEAM_ID` | Ten-character Team ID from [Membership details](https://developer.apple.com/account/) |
| `ASC_ISSUER_ID` | Issuer ID shown above the App Store Connect team keys |
| `ASC_KEY_ID` | Key ID for the new team key |
| `ASC_PRIVATE_KEY` | Entire original multiline `.p8` text, including the BEGIN and END lines, with no extra encoding |

The upload step writes the key to a temporary file on the GitHub-hosted Mac and removes it on exit. Build checks require no Apple secrets. No Apple Account password or device registration is used.

## Run from your phone

1. Review the changes and merge the setup into the default branch when ready. GitHub only enables the manual run button once the workflow exists on the default branch.
2. In [Actions → Byheart TestFlight](https://github.com/RENDRlabworks/byheart/actions/workflows/byheart-testflight.yml), tap **Run workflow**, select **main**, check **Upload to TestFlight for internal testing** and leave **Use iCloud** off. Start the run. Leaving both unchecked runs the checks alone.
3. The workflow checks the bundle IDs, build numbers and App Group entitlements of the app and the share extension in a Release archive, then runs the unit tests. The separate upload job uses the Apple team and Xcode cloud signing. Builds use the workflow run and attempt numbers. Ordinary pushes never upload.
4. After Apple finishes processing, open **Apps → Byheart → TestFlight → Internal Testing**. Create an internal group, add your own App Store Connect user and add the build. You can enable automatic distribution to that group for future uploads.
5. Open the invitation on your iPhone in [TestFlight](https://apps.apple.com/app/testflight/id899247664). Install Byheart. Save one quote in the app, then select text in Safari, tap **Share** and choose **Byheart**. Use **More** to enable the extension if needed. Confirm that both quotes appear after reopening Byheart.

These builds are restricted to internal TestFlight testing. The workflow does not submit an App Store release. TestFlight builds expire after 90 days. Export a JSON backup from Byheart before deleting a local-only build or changing storage modes. The browser preview has its own library.

## Keep what each build wrote

An update must open every library and every export that an earlier build wrote. `ByheartTests/Fixtures` has both from earlier builds, always with the same invented quotes, and the unit tests open them all. Add a pair for each App Store release, and after an upload that changed how quotes are saved or exported:

1. In [Actions → Byheart](https://github.com/RENDRlabworks/byheart/actions/workflows/byheart.yml), open the run of the commit you uploaded and download `results-system`. GitHub keeps it for 7 days.
2. Copy `fixtures/Byheart.store` and `fixtures/Byheart.json` from it to `ByheartTests/Fixtures`, and name both after the build, such as `build-16.1.store` and `build-16.1.json`. Never change or remove the ones that are there.

## Optional iCloud sync

Keep the local option for a first preview. The workflow changes only a temporary copy of the project and sets `BYHEART_LOCAL_PREVIEW` for that archive. Standard project builds retain their existing configuration.

For sync, enable iCloud with CloudKit and Push Notifications on the main ID, associate `iCloud.com.rendrlabworks.byheart` and keep the same App Group on all three IDs. Initialize the development schema with a tagged quote using the normal development build described in [README](README.md). Review and deploy the schema to production in [CloudKit Console](https://icloud.developer.apple.com/). Only then check **Use iCloud**. The workflow never deploys a schema for you.

## Troubleshooting

- **No Run workflow button:** Check that the workflow is on main, Actions is enabled and your account has write access.
- **Missing secret:** Confirm the environment name, branch rule and four exact names above. Never print their contents for debugging.
- **Signing or profile error:** Check the team, cloud-signing permissions, each App ID and its group assignment. Each extension needs its own ID.
- **No app record:** Check the main bundle ID and the selected team in App Store Connect. The first build must match an existing record.
- **Upload succeeded but no installation:** Check processing, compliance questions and group membership in App Store Connect. Start a fresh workflow for a replacement build.

[Apple app capabilities](https://developer.apple.com/help/account/identifiers/enable-app-capabilities/) · [API key access](https://developer.apple.com/help/app-store-connect/get-started/app-store-connect-api/) · [Cloud signing](https://developer.apple.com/videos/play/wwdc2021/10204/) · [Internal testing](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/) · [GitHub environments](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments)
