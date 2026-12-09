# Aero Island — Android flight simulator prototype

Godot 4.7.2 / GDScript project for an offline, landscape Android 3D flight simulator. Target: Android 8+ / arm64, including Redmi Note 10 Pro.

## Build
The GitHub Actions workflow at `.github/workflows/android-apk.yml` validates the project and exports a debug APK. Open the Actions tab and download the `AeroIsland-Android-APK` artifact after a successful run.

## Current prototype
Includes a low-poly island, two runways, three aircraft presets, arcade flight forces, touch input, three camera positions, basic HUD, landing/crash handling, ring and route markers, and local settings/records.

This is an early prototype. It has not yet been validated on the target phone; gameplay completeness, input feel, installability, performance, and long-session stability still require device testing. Some requirements in the original design brief are not implemented yet.
