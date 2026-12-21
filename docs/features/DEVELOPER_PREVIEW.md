# Fork preview builds

Tags matching `vorssaint-preview-*` build an Apple Silicon preview through GitHub Actions. The preview uses `Vorssaint.app` and bundle identifier `com.vorssaint.utils`. The workflow validates the name, identifier, signature and self-test, then uploads a ZIP, SHA-256 checksum and source revision.

The preview includes the LocalSend helper and expects Homebrew libmtp on the receiving Mac for Android USB transfer. It is an ad-hoc-signed testing artifact. Stable and beta releases require the fork’s protected Developer ID signing workflow. A local integrated build can use `VORSSAINT_DEV_MTP=1 VORSSAINT_DEV_LOCALSEND=1 ./build.sh --fork-integrations` with libmtp and Rust 1.97.1 installed. Use `./build.sh --dev` for a separate, isolated developer app.

The shared bundle ID gives the fork the original preferences domain. macOS evaluates the app’s code signature for protected grants. Switching from an upstream-signed installation can require granting permissions once for the fork.
