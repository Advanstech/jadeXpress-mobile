# Google Play Data Safety Draft

This is a submission draft for owner review, not a substitute for the current Play Console definitions or a legal review.

## App behavior confirmed from the current build

- Internal staff app; no public registration.
- HTTPS production API.
- Authentication tokens and local theme preference stored with `flutter_secure_storage`.
- Server-enforced staff role and branch scope.
- Login and business actions can produce server audit records.
- Android manifest requests Internet access only.
- No camera, contacts, microphone, precise location or photo-library access.
- No advertising or analytics SDK is declared in `pubspec.yaml`.
- No in-app purchases.

## Draft answers

| Question | Draft answer |
|---|---|
| Does the app collect or share required user data? | Yes — staff account and operational data is processed to provide the service. |
| Is all collected data encrypted in transit? | Yes — production uses HTTPS. |
| Do you provide a way for users to request data deletion? | Staff can contact JadeXpress support or their administrator. Confirm the Play Console account-deletion requirements for staff-only apps. |
| Is data collected optional? | Staff identity, authentication and business activity are required for the app's purpose. |
| Is data used for advertising or marketing? | No. |
| Is data sold? | No. |

## Categories to review in Play Console

- **Personal info:** staff name and email address.
- **App activity:** audited in-app actions such as approvals, sign-ins and branch switches.
- **Device or other IDs:** technical request information such as IP address, if Google's current definition applies to the server logs.

Confirm which server-generated technical records count as app-collected data under the current questionnaire, and describe processing by infrastructure providers accurately.

## Do not declare unless the implementation changes

- Location data.
- Contacts.
- Photos or videos.
- Camera or microphone.
- Financial information such as payment card numbers. The manager app does not collect card details.
- Health data. The app manages a retail business; it is not a patient-health record app.
- Advertising identifiers or third-party analytics.
