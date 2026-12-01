-- Marks each production lead delivered to RD Station CRM (claimed atomically by submit-lead and rd-crm-sync).
alter table public.leads add column if not exists rd_crm_sent_at timestamptz;
