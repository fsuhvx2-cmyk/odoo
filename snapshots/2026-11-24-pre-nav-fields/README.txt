Snapshot BEFORE navigation drawer + city/venue search-create changes (2026-11-24).

Contains:
  mobile-dist-web/  — last known good Flutter web under /app/ (base href=/app/)

Rollback web only (instant):
  rsync -a --delete snapshots/2026-11-24-pre-nav-fields/mobile-dist-web/ mobile/dist/web/

Rollback full UI later: restore dart/py from git or from
  snapshots/2026-11-24-with-nav-fields (this is the NEW code — for comparison)
  Pre-nav dart sources reconstructed in restore_pre_nav_sources.sh if needed.
