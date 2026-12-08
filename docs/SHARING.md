# Sharing and releases

This repository is currently public. Its existing licence remains in effect; public visibility does not itself grant an open-source licence.

Friends can download the 1.3.0 testing release from GitHub Releases, or build the current source on a Mac. The existing version 1.2 file in downloads is historical.

To prepare a current installable release, update the bundle version/build numbers and changelog, run the automated and manual checks, then run `./package.command`. Review the resulting ZIP and checksum before sharing. The builder produces ad-hoc signed, non-notarized output. Apple Developer ID signing and notarization are separate release work.

Do not package personal history, Keychain data, exported CSVs, private connection tokens, or the entire development workspace. Every user connects their own Notion database. See INSTALL.md for installation guidance.
