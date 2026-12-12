# Bike Components privacy policy

Last updated: 2026-12-12

Bike Components is an iPhone and iPad app that reads your bikes and rides from Strava to track wear on your bikes' components. This policy explains what the app reads, where it keeps it, who else handles it and how to have it deleted. Strava's own handling of your data is covered by [Strava's privacy policy](https://www.strava.com/legal/privacy), which this policy doesn't change.

## Who is responsible

The app's developer, the owner of the GitHub account [cebartling](https://github.com/cebartling), is responsible for the data the app handles. To contact them, open an issue in the app's repository: <https://github.com/cebartling/bike-components-2026/issues>.

## What the app reads from Strava

Only after you connect your Strava account, and only with the permissions you grant (`read`, `profile:read_all` and `activity:read_all`), the app reads:

- **Your profile,** to find your bikes. Only the bikes are kept.
- **Your bikes:** each bike's Strava ID, name, brand, model, frame type, description, distance and whether it is your primary bike.
- **Your activities,** including private ones. Only cycling activities are kept: each one's Strava ID, name, sport type, whether it was on a trainer, the bike it was ridden on, its start time and time zone, distance, moving and elapsed time, and elevation gain.

The app never changes anything in Strava.

## Where it is kept

- **Strava data stays on your device,** apart from each bike's Strava ID (below). It is kept in a cache file in the app's storage on each device that connects, which isn't included in device backups. It is refreshed when you open the app and the last refresh is more than a day old, or when you ask. It isn't shown once its last refresh is more than 48 hours old, and the next time the app opens after that, anything no refresh has returned for 7 days is deleted. Anything Strava stops returning is removed when the next refresh completes.
- **Your Strava sign-in** (the tokens Strava issues to the app) is kept in the device's Keychain, on that device only. It isn't synced, and it can't be restored to another device from a backup.
- **What you enter in the app** is kept on your device and synced through your private iCloud database by Apple, so your other devices see it: your bikes and their names, and your components. For each component, that is its kind, the name, brand, model and notes you give it, its purchase date, when you retired it, its service interval, which bike it was on and when, and the date and notes of each service you log. Its wear isn't kept: the app works it out from your Strava rides on the device when it shows it. The only Strava value kept there is each bike's Strava ID, which links it to your Strava bike. Only you can read your private iCloud database; the developer can't. Apple's handling is covered by [Apple's privacy policy](https://www.apple.com/legal/privacy/).

## Who else handles it

- **Strava.** The app reads your data directly from Strava's API. Strava may collect data about how the app uses its API.
- **The developer's sign-in service.** When you connect, when the app renews its access and when you disconnect, the app sends Strava's authorization code or tokens to a small service the developer runs on Cloudflare Workers. It passes them to Strava and returns Strava's answer. When you connect, that answer includes a summary of your Strava profile (such as your name), which the service drops; if Strava sends it notifications about your account, it drops them too. It stores no codes, tokens or Strava data, and doesn't log them or your Strava ID. It never sees your bikes or rides. Cloudflare processes your device's IP address to deliver these requests and to limit how often they can be made.
- **Apple,** for iCloud sync (above), and for crash reports if you choose to share them with developers in your device's settings.

The developer, Strava, Cloudflare and Apple may handle this data in the United States and other countries outside the UK and the EEA.

The app has no analytics, advertising or tracking, and no third-party code that collects data. The developer doesn't keep your Strava data, your bikes or your rides, and nothing is sold or shared for any other purpose.

## Why

The app reads your Strava data because you ask it to, by connecting your Strava account after reading what it will read. That consent is the legal basis (GDPR and UK GDPR Article 6(1)(a)). You can withdraw it at any time.

## Your choices and rights

- **Disconnect** on the app's Strava screen. The app tells Strava to remove its access, deletes the Strava data and sign-in on that device, and removes the Strava ID from every bike, on every device. What you entered stays.
- **Remove Bike Components in Strava's settings** (<https://www.strava.com/settings/apps>). The next time the app syncs on a device, Strava refuses it, and the app deletes that device's Strava data and asks you to reconnect. Disconnect in the app as well to remove the Strava IDs from your bikes.
- **Delete the app** to delete its Strava data and what you entered on that device. iOS keeps the app's Strava sign-in in the Keychain after the app is deleted, and Strava keeps the app's access, so disconnect in the app first, or remove Bike Components in Strava's settings. What you entered stays in your iCloud until you delete it in the app or in your iCloud settings.
- **See what the app keeps:** your Strava bikes are shown on the app's Strava screen. Rides aren't shown yet.

Under the GDPR and the UK GDPR you can also ask for access to your data, its correction or deletion, restriction of or objection to its use, and a copy of it, and you can complain to your data protection authority. Because the developer doesn't hold your data, most of these are done in the app as described above. For anything else, open an issue in the app's repository. Issues are public, so don't include personal data in one: say what you need, and the developer will reply there with how to continue privately.

## Changes

Changes to this policy are made in the app's public repository, where every earlier version stays visible in its history. The date at the top shows the last change.
