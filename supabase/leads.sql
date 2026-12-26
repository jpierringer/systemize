-- Systemize.cc lead capture (Supabase)
-- Run once in the Supabase SQL editor.
-- Afterwards: Project Settings > API > "Exposed schemas" > add `systemize`.

create schema if not exists systemize;

create table if not exists systemize.leads (
  id          uuid primary key default gen_random_uuid(),
  created_at  timestamptz not null default now(),
  name        text not null check (char_length(name) between 1 and 120),
  business    text not null check (char_length(business) between 1 and 160),
  email       text not null check (char_length(email) between 5 and 200 and email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  phone       text check (phone is null or char_length(phone) <= 40),
  message     text not null check (char_length(message) between 1 and 4000),
  source      text not null default 'systemize.cc' check (char_length(source) <= 60),
  status      text not null default 'new'   -- new / contacted / booked / closed (edit in the dashboard)
);

alter table systemize.leads enable row level security;

-- The public website (anon key) may INSERT only. It cannot read, update or delete.
drop policy if exists "anon can submit a lead" on systemize.leads;
create policy "anon can submit a lead"
  on systemize.leads for insert
  to anon
  with check (status = 'new');

grant usage on schema systemize to anon, authenticated, service_role;
grant insert on systemize.leads to anon;
grant all on systemize.leads to service_role;
grant select, update on systemize.leads to authenticated;

-- You read your leads in the Supabase Table Editor (it uses the service role),
-- or: select * from systemize.leads order by created_at desc;
