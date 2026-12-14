# Nightly build scripts

- [`cleanup_storage.js`](cleanup_storage.js) lists or deletes old nightly images in Google Cloud Storage.
- [`generate_nightly_page.js`](generate_nightly_page.js) generates the nightly download page from images listed in Google Cloud Storage.
- [`package-image.py`](package-image.py) packages a built OctoPi image into a versioned ZIP and writes a provenance manifest with checksums.
- [`update_git_mirrors`](update_git_mirrors) fetches updates for local Git mirrors, prunes stale refs, and refreshes their server metadata.
