# Aero Island — offline Android flight simulator

Godot 4.7.2 / GDScript project. Target: Android arm64, including Redmi Note 10 Pro.

## v0.4 development direction
- Large archipelago with multiple satellite islands.
- Improved aerodynamic model: local-angle-of-attack lift, airflow-relative lift direction, induced and landing-gear drag, smoother overspeed drag.
- Free flight as the sole active game mode for this milestone.
- Eight to ten aircraft are planned; the current repository still contains three aircraft presets.
- GPS/navigation and aircraft selection are planned follow-up tasks.

## Build
The GitHub Actions workflow validates and exports a debug APK. Download the `AeroIsland-Android-APK` artifact from a successful run.

## Important
This is an in-development prototype. The APK must be tested on the target phone; the physics model is an approximation and is not certified or a substitute for real flight dynamics.