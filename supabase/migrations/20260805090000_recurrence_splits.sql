-- =============================================================
-- 0013 — Recorrências: rateio pela casa
-- =============================================================
-- Uma recorrência com member_id nulo já representa "custo da casa"
-- (mesmo mecanismo usado em transactions). O que faltava era lembrar
-- ENTRE quais membros dividir toda vez que a recorrência é lançada,
-- para não pedir de novo a cada confirmação.
alter table public.recurrences
  add column if not exists split_member_ids uuid[];

comment on column public.recurrences.split_member_ids is
  'Quando preenchido, o lançamento gerado por esta recorrência é da '
  'casa (member_id nulo) e vira rateio em transaction_splits entre '
  'estes membros. Nulo/vazio = recorrência normal de um membro.';
