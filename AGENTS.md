# PrioCar release workflow

Whenever a change affects what people see or can do, update the corresponding parts of the existing PrioCar website in the same task. The website checkout is normally next to this repository at `../priocar-website`. Its README describes the tour, image files and browser checks.

- For every 3D animation change, render and inspect the finished vehicle and its motion in context. Compare silhouettes with real side profiles privately. Check day and night, contact shadows, lighting, glass, doors and landscape projection. Correct issues and inspect the new renders again before publishing. Only show the finished models on the website.
- Keep Leistungsmodus enabled by default for high fidelity. Preserve forecasting quality, live data, vehicle animation and navigation in the lower-load mode.
- Review the relevant screenshots, captions, alternative text, feature descriptions, FAQs, data sources and setup instructions. Use actual app captures with simulated data clearly identified. Keep older examples dated.
- Keep the in-app instructions, README and docs consistent. Run the website smoke test after relevant changes and verify the existing deployments, preserving their access settings.
- Keep private builds, restricted integrations, credentials and personal information out of public sources and web assets. Internal changes that do not affect the website need no editorial changes.
- Distribute the latest signed APK and checksum through the private website download service described in the website README. Verify the download before announcing a build. Keep APKs and app bundles out of GitHub Releases, Git LFS, Packages, and Actions artifacts. Use local builds and tests.
