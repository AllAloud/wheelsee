"""Only explicit pinned architecture feeds and 32-byte Ed25519 public keys."""
import base64
import os
import plistlib
import sys
from urllib.parse import urlparse

path, arch = sys.argv[1:]
if arch not in ("arm64", "x86_64"):
    raise SystemExit("Unsupported updater architecture")
feed = os.environ.get("WHEELSEE_UPDATE_FEED_URL", "")
key = os.environ.get("WHEELSEE_UPDATE_PUBLIC_KEY", "")
url = urlparse(feed)
if (url.scheme != "https" or not url.hostname or url.username is not None
    or url.password is not None or url.query or url.fragment
    or url.path.rsplit("/", 1)[-1] != f"appcast-{arch}.xml"):
    raise SystemExit("Expected HTTPS architecture-specific appcast")
try:
    assert len(base64.b64decode(key, validate=True)) == 32
except (ValueError, AssertionError):
    raise SystemExit("Expected valid 32-byte base64 EdDSA public key")
with open(path, "rb") as f:
    info = plistlib.load(f)
info.update(SUFeedURL=feed, SUPublicEDKey=key, SURequireSignedFeed=True,
            SUVerifyUpdateBeforeExtraction=True, SURequireFeedBundleIdentifier=True,
            SUEnableAutomaticChecks=False, SUAutomaticallyUpdate=False,
            SUAllowsAutomaticUpdates=True, SUEnableSystemProfiling=False,
            SUSendProfileInfo=False)
with open(path, "wb") as f:
    plistlib.dump(info, f)
