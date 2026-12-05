-- Rebuild Beeri's (RDB) Deuteronomy 19 timings against its rebuilt audio.
--
-- The RDB source's Deuteronomy 18 file ends with our Deuteronomy 19:1 (the
-- source's chapter boundary falls one verse later). The audio from 3:50.5
-- (230.5s) to the end of the old 018.mp3 has been moved to the front of the
-- rebuilt 019.mp3, and 018.mp3 has been trimmed at the same point. The moved
-- segment is now Deuteronomy 19:1; the old 019.mp3 (which begins with our
-- 19:2) follows it, so every remaining verse shifts up by one.
--
-- The rebuilt 018.mp3 and 019.mp3 must be deployed to the audio CDN together
-- with this migration. Deuteronomy 18 needs no timing change: its final verse
-- already has a null end, so against the trimmed file it plays to 230.5s.
--
-- These timings are absolute against the rebuilt 019.mp3 (14.112s of moved
-- audio followed by the old file). The old source's final start (244.227) is
-- beyond the end of the old 019.mp3 and is not a real verse; it is omitted.

begin;

-- Sets a chapter's timings absolutely from an explicit list of verse
-- starts (verse 1 first). It validates that the list covers every verse of
-- the chapter, and re-applying rebuilds the same rows deterministically.
create function pg_temp.rebuild_chapter_timings(
  p_recording text,
  p_book integer,
  p_chapter integer,
  p_starts double precision[]
) returns integer
language plpgsql as $$
declare
  v_verses integer;
begin
  select count(*) into v_verses
    from verse v
   where v.book_id = p_book and v.chapter = p_chapter;

  if v_verses = 0 then
    raise exception 'no such chapter: book % chapter %', p_book, p_chapter;
  end if;

  if array_length(p_starts, 1) <> v_verses then
    raise exception
      'chapter %.% (%) has % verses but % starts were given',
      p_book, p_chapter, p_recording, v_verses, array_length(p_starts, 1);
  end if;

  delete from verse_audio_timing t
    using verse v
   where v.id = t.verse_id
     and t.recording_id = p_recording
     and v.book_id = p_book and v.chapter = p_chapter;

  insert into verse_audio_timing (verse_id, recording_id, start, "end")
  select v.id, p_recording, s.start,
         lead(s.start) over (order by s.verse_no)
    from verse v
    join unnest(p_starts) with ordinality as s(start, verse_no)
      on s.verse_no = v.number
   where v.book_id = p_book and v.chapter = p_chapter;

  return v_verses;
end;
$$;

-- Deuteronomy 19 (RDB) — rebuilt audio: 19:1 moved from the end of 18.mp3
-- (at 3:50.5), followed by the old 19.mp3 from its start.
select pg_temp.rebuild_chapter_timings('RDB', 5, 19,
  array[
  0, 14.727, 24, 36, 49.5, 68.5, 85, 92, 105.5, 125, 137.5, 150, 160, 169, 184, 199,
  205, 217, 226, 234, 244]);

commit;
