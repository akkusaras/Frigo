# frigo

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## AI Photo & Receipt Scanner (Gemini API Setup)

Frigo's photo and receipt recognition feature is powered by the **Google Gemini API**. For security reasons, no API key is included in this repository—each user must supply their own free API key from [Google AI Studio](https://aistudio.google.com).

### Adding Your API Key in Android Studio
1. Open the project in Android Studio.
2. Click **`main.dart`** in the top toolbar (next to the green Run button) and select **Edit Configurations...**.
3. In the **Additional run args** field, paste:
   ```text
   --dart-define=GEMINI_API_KEY=YOUR_API_KEY_HERE
