-- Fix (2026-12-15): "Couldn't save to your stats: column st.mastery does not exist".
-- The snooker migration's record_frame keeps cue mastery in stats.mastery, but that column comes from
-- 20261204170000_cue_mastery.sql, which this database never had. This adds the column and drops the old
-- 9-argument record_frame that cue_mastery would have dropped, so there is one record_frame (the snooker one).
-- Mastery starts empty: wins from before this count only on the device they were played on (as they did until now).
-- Safe to run again.

alter table public.stats add column if not exists mastery jsonb not null default '{}'::jsonb;
drop function if exists public.record_frame(text, boolean, int, int, int, int, int, int, int);
