// Airtable automation (base appYLepmTBjd39JSF), set up by the base owner:
//   Trigger: "When a record is created" — table Applications
//   Action:  "Run a script" — paste this file
//     Input variable  recordId  = Airtable record ID (from the trigger)
//     Secret          syncSecret = the airtable-sync function's SYNC_SECRET
// Onboards the applicant into the portal seconds after they apply. The nightly reconcile in
// Supabase catches anything this misses, so a failed run here isn't urgent.

const { recordId } = input.config();
const res = await fetch("https://nypoyjirtyqrjfhdgbho.supabase.co/functions/v1/airtable-sync", {
  method: "POST",
  headers: { "content-type": "application/json", "x-sync-secret": input.secret("syncSecret") },
  body: JSON.stringify({ recordId }),
});
const body = await res.text();
console.log(res.status, body);
if (!res.ok) throw new Error(`Portal sync failed (${res.status}): ${body}`);
