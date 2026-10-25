-- INPUT-03: seed from the live Airtable multiselect
-- "What types of outside support would be most valuable to your startup right now?"
-- (base appYLepmTBjd39JSF, table tblkU3R3Cihaq2y9H, field fldWC8PdcjHdUPKcB), read 2026-10-25.
-- `airtable_label` must stay byte-identical to the Airtable option name; the sync maps on it.
insert into portal.support_categories (slug, label, airtable_label, sort) values
  ('fundraising', 'Fundraising / Investor Support',          'Fundraising / Investor Support',          10),
  ('finance',     'Finance / Accounting',                    'Finance / Accounting',                    20),
  ('legal',       'Legal',                                   'Legal',                                   30),
  ('gtm',         'Go-to-Market (GTM) / Sales & Marketing',  'Go-to-Market (GTM) / Sales & Marketing',  40),
  ('product',     'Product / Engineering',                   'Product / Engineering',                   50),
  ('operations',  'Operations',                              'Operations',                              60),
  ('hiring',      'Hiring / Talent',                         'Hiring / Talent',                         70)
on conflict (slug) do update
  set label = excluded.label, airtable_label = excluded.airtable_label, sort = excluded.sort;
