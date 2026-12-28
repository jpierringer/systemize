-- Systemize.cc lead capture. Already applied to the jp_projects Supabase project (Dec 28 2026).
-- The website can only call public.systemize_submit_lead(); the leads table is private.
-- Read leads in the Supabase SQL editor:
--   select * from systemize.leads order by created_at desc;

create schema if not exists systemize;
revoke all on schema systemize from public, anon, authenticated;

create table systemize.leads (
  id          uuid primary key default gen_random_uuid(),
  created_at  timestamptz not null default now(),
  name        text not null check (char_length(name) between 1 and 120),
  business    text not null check (char_length(business) between 1 and 160),
  email       text not null check (char_length(email) between 5 and 200 and email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  phone       text check (phone is null or char_length(phone) <= 40),
  message     text not null check (char_length(message) between 1 and 4000),
  source      text not null default 'systemize.cc' check (char_length(source) <= 60),
  status      text not null default 'new'   -- new / contacted / booked / closed
);
create index leads_created_at_idx on systemize.leads (created_at desc);
alter table systemize.leads enable row level security;
revoke all on systemize.leads from public, anon, authenticated;

-- Submit-only entry point, capped at 30 leads an hour to blunt spam.
create function public.systemize_submit_lead(p_name text, p_business text, p_email text, p_message text, p_phone text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if (select count(*) from systemize.leads where created_at > now() - interval '1 hour') >= 30 then
    raise exception 'Too many submissions, try again later';
  end if;
  insert into systemize.leads (name, business, email, phone, message)
  values (btrim(p_name), btrim(p_business), btrim(p_email), nullif(btrim(p_phone), ''), btrim(p_message));
end $$;
revoke all on function public.systemize_submit_lead(text,text,text,text,text) from public, authenticated;
grant execute on function public.systemize_submit_lead(text,text,text,text,text) to anon;

-- Email alert for each new lead, sent through Resend. Does nothing until a Vault secret
-- named systemize_resend_key exists. Replace the alert address if you reuse this file.
create function systemize.notify_new_lead() returns trigger
language plpgsql security definer set search_path = '' as $$
declare k text;
begin
  select decrypted_secret into k from vault.decrypted_secrets where name = 'systemize_resend_key' limit 1;
  if k is not null then
    perform net.http_post(
      url := 'https://api.resend.com/emails',
      headers := jsonb_build_object('Authorization', 'Bearer ' || btrim(k), 'Content-Type', 'application/json'),
      body := jsonb_build_object(
        'from', 'Systemize website <leads@systemize.cc>',
        'to', jsonb_build_array('YOUR_ALERT_ADDRESS'),
        'reply_to', new.email,
        'subject', 'New lead: ' || regexp_replace(new.business, '\s+', ' ', 'g'),
        'text', 'Name: ' || new.name || E'\nBusiness: ' || new.business || E'\nEmail: ' || new.email
                || E'\nPhone: ' || coalesce(new.phone, '-') || E'\n\n' || new.message));
  end if;
  return new;
exception when others then
  return new; -- an alert problem must never lose a lead
end $$;
revoke all on function systemize.notify_new_lead() from public, anon, authenticated;
create trigger leads_notify after insert on systemize.leads for each row execute function systemize.notify_new_lead();
