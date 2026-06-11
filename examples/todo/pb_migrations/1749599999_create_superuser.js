/// <reference path="../pb_data/types.d.ts" />
migrate((app) => {
  const superusers = app.findCollectionByNameOrId("_superusers");
  const record = new Record(superusers);
  record.set("email", "admin@orbital.local");
  // Random, unknown, and not needed: this exists only so PocketBase finds a
  // superuser already in place and skips its first-run browser installer.
  // The admin UI isn't part of this app's flow (OrbitalOpenPath is "/").
  record.set("password", $security.randomString(30));
  app.save(record);
}, (app) => {
  try {
    const record = app.findAuthRecordByEmail("_superusers", "admin@orbital.local");
    app.delete(record);
  } catch {
    // already gone
  }
});
