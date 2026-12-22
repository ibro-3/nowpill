/// Current database / export envelope schema version.
///
/// Lives in the domain layer so the pure sync merge can advertise the current
/// version without importing `lib/data` (the export service re-exports it as
/// `kExportSchemaVersion`).
const int kSchemaVersion = 16;
