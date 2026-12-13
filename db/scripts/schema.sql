--
-- PostgreSQL database dump
--

\restrict 1NhQ6dr5BCmCqZL3C7pcdQ68FMFeBoyIpVb2nCTTVh9kr3UhVNO2eBjEBIjDQ0S

-- Dumped from database version 18.7 (Debian 18.7-1.pgdg13+5)
-- Dumped by pg_dump version 18.7 (Debian 18.7-1.pgdg13+5)

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: public; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA public;


--
-- Name: SCHEMA public; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON SCHEMA public IS 'standard public schema';


--
-- Name: email_status; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.email_status AS ENUM (
    'UNVERIFIED',
    'VERIFIED',
    'BOUNCED',
    'COMPLAINED'
);


--
-- Name: gloss_source; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.gloss_source AS ENUM (
    'USER',
    'IMPORT'
);


--
-- Name: gloss_state; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.gloss_state AS ENUM (
    'APPROVED',
    'UNAPPROVED'
);


--
-- Name: job_status; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.job_status AS ENUM (
    'pending',
    'in-progress',
    'complete',
    'error'
);


--
-- Name: language_role; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.language_role AS ENUM (
    'ADMIN',
    'TRANSLATOR',
    'VIEWER'
);


--
-- Name: resource_code; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.resource_code AS ENUM (
    'BDB',
    'LSJ',
    'STRONGS'
);


--
-- Name: system_role; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.system_role AS ENUM (
    'ADMIN'
);


--
-- Name: text_direction; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.text_direction AS ENUM (
    'ltr',
    'rtl'
);


--
-- Name: user_status; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.user_status AS ENUM (
    'active',
    'disabled'
);


--
-- Name: decrement_suggestion(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.decrement_suggestion() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
begin
    if old.state = 'APPROVED'
        and (new.gloss <> old.gloss or new.state <> 'APPROVED')
        and (select count(*) from phrase_word where phrase_id = old.phrase_id) = 1
    then
        update lemma_form_suggestion as c
        set
            count = c.count - 1
        where c.gloss = old.gloss
            and c.language_id = (select language_id from phrase where id = old.phrase_id)
            and c.form_id in (
                select w.form_id from word as w
                join phrase_word as phw on phw.word_id = w.id
                join phrase as ph on phw.phrase_id = ph.id
                where ph.id = old.phrase_id
            );
    end if;

    return null;
end;
$$;


--
-- Name: decrement_suggestion_after_phrase_delete(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.decrement_suggestion_after_phrase_delete() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
declare
    t_gloss text;
begin
    if new.deleted_at is not null
        and (select count(*) from phrase_word where phrase_id = new.id) = 1
    then
        -- Ignore phrases with unapproved glosses.
        select gloss.gloss into t_gloss
        from gloss
        where phrase_id = new.id
            and state = 'APPROVED';
        if not found then
            return null;
        end if;

        update lemma_form_suggestion as c
        set
            count = c.count - 1
        where c.gloss = t_gloss
            and c.language_id = new.language_id
            and c.form_id in (
                select w.form_id from word as w
                join phrase_word as phw on phw.word_id = w.id
                where phw.phrase_id = new.id
            );
    end if;

    return null;
end;
$$;


--
-- Name: generate_gloss_statistics_for_week(timestamp with time zone); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.generate_gloss_statistics_for_week(d timestamp with time zone) RETURNS void
    LANGUAGE sql
    AS $_$
    insert into weekly_gloss_statistics (week, language_id, book_id, user_id, approved_count, unapproved_count)
    select
        (date_bin('7 days', date_trunc('day', $1), timestamptz '2024-12-15 00:00:00 UTC')),
        log.language_id, log.book_id, log.updated_by,
        count(*) filter (where log.state = 'APPROVED'),
        count(*) filter (where log.state = 'UNAPPROVED')
    from (
        select
            distinct on (log.phrase_id, phrase_word.word_id, verse.book_id)
            log.updated_by,
            log.state,
            phrase.language_id,
            verse.book_id
        from (
            (
                select phrase_id, updated_by, updated_at, gloss, state
                from gloss
            ) union all (
                select phrase_id, updated_by, updated_at, gloss, state
                from gloss_history
            )
        ) log
        join phrase on phrase.id = log.phrase_id
        join phrase_word on phrase_word.phrase_id = phrase.id
        join word on word.id = phrase_word.word_id
        join verse on verse.id = word.verse_id
        where log.updated_at < (date_bin('7 days', date_trunc('day', $1), timestamptz '2024-12-15 00:00:00 UTC'))
            and (phrase.deleted_at is null
                or phrase.deleted_at < (date_bin('7 days', date_trunc('day', $1), timestamptz '2024-12-15 00:00:00 UTC')))
        order by log.phrase_id, phrase_word.word_id, verse.book_id, log.updated_at desc
    ) log
    group by log.language_id, log.book_id, log.updated_by
    order by log.language_id, log.book_id, log.updated_by
    on conflict (language_id, book_id, user_id, week)
    do update set
        approved_count = excluded.approved_count,
        unapproved_count = excluded.unapproved_count;
$_$;


--
-- Name: generate_ulid(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.generate_ulid() RETURNS uuid
    LANGUAGE sql
    AS $$
        SELECT (lpad(to_hex(floor(extract(epoch FROM clock_timestamp()) * 1000)::bigint), 12, '0') || encode(gen_random_bytes(10), 'hex'))::uuid;
    $$;


--
-- Name: generate_weekly_contribution_stats(timestamp with time zone); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.generate_weekly_contribution_stats(d timestamp with time zone) RETURNS void
    LANGUAGE sql
    AS $_$
    insert into weekly_contribution_statistics (
        week,
        language_id,
        user_id,
        approved_count,
        revoked_count,
        edited_approved_count,
        edited_unapproved_count
    )
    select
        date_bin('7 days', date_trunc('day', $1), timestamptz '2024-12-15 00:00:00 UTC'),
        changed_phrase.language_id,
        changed_phrase.updated_by,
        coalesce(count(*) filter (
            where changed_phrase.state = 'APPROVED'
                and coalesce(prev_phrase.state, 'UNAPPROVED') = 'UNAPPROVED'
        ), 0) as words_approved,
        coalesce(count(*) filter (
            where changed_phrase.state = 'UNAPPROVED'
                and coalesce(prev_phrase.state, 'UNAPPROVED') = 'APPROVED'
        ), 0) as words_revoked,
        coalesce(count(*) filter (
            where changed_phrase.gloss <> coalesce(prev_phrase.gloss, '')
                and changed_phrase.state = 'APPROVED'
                and coalesce(prev_phrase.state, 'UNAPPROVED') = 'APPROVED'
        ), 0) as words_approved_edited,
        coalesce(count(*) filter (
            where changed_phrase.gloss <> coalesce(prev_phrase.gloss, '')
                and changed_phrase.state = 'UNAPPROVED'
                and coalesce(prev_phrase.state, 'UNAPPROVED') = 'UNAPPROVED'
        ), 0) as words_unapproved_edited
    from (
        select
            distinct on (ph.language_id, phw.word_id)
            ph.language_id, phw.word_id,
            log.*
        from (
            (
                select phrase_id, updated_by, updated_at, gloss, state
                from gloss
            ) union all (
                select phrase_id, updated_by, updated_at, gloss, state
                from gloss_history
            ) union all (
                select
                    id as phrase_id,
                    deleted_by as updated_by,
                    deleted_at as updated_at,
                    '' as gloss,
                    'UNAPPROVED' as state
                from phrase
                where deleted_by is not null and deleted_at is not null
            )
        ) log
        join phrase_word phw on phw.phrase_id = log.phrase_id
        join phrase ph on ph.id = log.phrase_id
        where log.updated_at > date_bin('7 days', date_trunc('day', $1), timestamptz '2024-12-15 00:00:00 UTC')
            and log.updated_at < date_bin('7 days', date_trunc('day', $1 + interval '7 days'), timestamptz '2024-12-15 00:00:00 UTC')
        order by ph.language_id, phw.word_id, log.updated_at desc
        ) changed_phrase
    left join lateral (
        select h.* from (
            (
                select phrase_id, updated_by, updated_at, gloss, state
                from gloss
                where exists (
                        select 1 from phrase_word phw
                        join phrase ph on ph.id = phw.phrase_id
                        where ph.id = gloss.phrase_id
                            and ph.language_id = changed_phrase.language_id
                            and phw.word_id = changed_phrase.word_id
                    )
                    and gloss.updated_at < date_bin('7 days', date_trunc('day', $1 - interval '7 days'), timestamptz '2024-12-15 00:00:00 UTC')
            ) union all (
                select
                    id as phrase_id,
                    deleted_by as updated_by,
                    deleted_at as updated_at,
                    '' as gloss,
                    'UNAPPROVED' as state
                from phrase
                where deleted_by is not null and deleted_at is not null
                    and phrase.language_id = changed_phrase.language_id
                    and exists (
                        select 1 from phrase_word phw
                        where phw.phrase_id = phrase.id
                            and phw.word_id = changed_phrase.word_id
                    )
                    and phrase.deleted_at < date_bin('7 days', date_trunc('day', $1 - interval '7 days'), timestamptz '2024-12-15 00:00:00 UTC')
            )
        ) h
        order by h.updated_at desc
        limit 1
    ) prev_phrase on true
    where changed_phrase.updated_by is not null
    group by changed_phrase.language_id, changed_phrase.updated_by
    on conflict (language_id, user_id, week)
    do update set
        approved_count = excluded.approved_count,
        revoked_count = excluded.revoked_count,
        edited_approved_count = excluded.edited_approved_count,
        edited_unapproved_count = excluded.edited_unapproved_count;
$_$;


--
-- Name: gloss_audit(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.gloss_audit() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    INSERT INTO gloss_history AS c (phrase_id, gloss, state, source, updated_at, updated_by)
    VALUES (OLD.phrase_id, OLD.gloss, OLD.state, OLD.source, OLD.updated_at, OLD.updated_by);

    RETURN NULL;
END;
$$;


--
-- Name: increment_suggestion(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.increment_suggestion() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
begin
    if new.state = 'APPROVED'
        and (old is null or new.gloss <> old.gloss or old.state <> 'APPROVED')
        and (select count(*) from phrase_word where phrase_id = new.phrase_id) = 1
    then
        insert into lemma_form_suggestion as c (language_id, form_id, gloss, count)
        select
            ph.language_id,
            w.form_id,
            new.gloss,
            1
        from word as w
        join phrase_word as phw on phw.word_id = w.id
        join phrase as ph on phw.phrase_id = ph.id
        where ph.id = new.phrase_id
        on conflict (language_id, form_id, gloss) do update
            set count = c.count + 1;
    end if;

    return null;
end;
$$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: ai_gloss_language; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_gloss_language (
    code text NOT NULL,
    name text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: audio_book_export; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.audio_book_export (
    recording_id text NOT NULL,
    book_id integer NOT NULL,
    s3_key text NOT NULL,
    sha256 text NOT NULL,
    size bigint NOT NULL,
    updated_at timestamp with time zone NOT NULL
);


--
-- Name: book; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.book (
    id integer NOT NULL,
    name text NOT NULL
);


--
-- Name: book_completion; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.book_completion (
    id integer NOT NULL,
    language_id uuid NOT NULL,
    book_id integer NOT NULL,
    refreshed_at timestamp with time zone NOT NULL,
    updated_at timestamp with time zone NOT NULL,
    completed_at timestamp with time zone
);


--
-- Name: book_completion_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.book_completion ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.book_completion_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: book_completion_progress; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.book_completion_progress (
    id integer NOT NULL,
    language_id uuid NOT NULL,
    book_id integer NOT NULL,
    user_id uuid,
    word_count integer NOT NULL
);


--
-- Name: book_completion_progress_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.book_completion_progress ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.book_completion_progress_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: verse; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.verse (
    id text NOT NULL,
    number integer NOT NULL,
    book_id integer NOT NULL,
    chapter integer NOT NULL
);


--
-- Name: word; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.word (
    id text NOT NULL,
    text text NOT NULL,
    verse_id text NOT NULL,
    form_id text NOT NULL
);


--
-- Name: book_word_map; Type: MATERIALIZED VIEW; Schema: public; Owner: -
--

CREATE MATERIALIZED VIEW public.book_word_map AS
 SELECT w.id AS word_id,
    v.book_id
   FROM (public.word w
     JOIN public.verse v ON ((v.id = w.verse_id)))
  WITH NO DATA;


--
-- Name: footnote; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.footnote (
    author_id uuid NOT NULL,
    "timestamp" timestamp with time zone NOT NULL,
    content text NOT NULL,
    phrase_id integer NOT NULL
);


--
-- Name: gloss; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.gloss (
    gloss text,
    state public.gloss_state DEFAULT 'UNAPPROVED'::public.gloss_state NOT NULL,
    phrase_id integer NOT NULL,
    source public.gloss_source,
    updated_at timestamp with time zone NOT NULL,
    updated_by uuid
);


--
-- Name: gloss_event; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.gloss_event (
    id uuid NOT NULL,
    phrase_id integer NOT NULL,
    language_id uuid NOT NULL,
    user_id uuid NOT NULL,
    "timestamp" timestamp with time zone NOT NULL,
    prev_gloss text NOT NULL,
    prev_state text NOT NULL,
    new_gloss text NOT NULL,
    new_state text NOT NULL,
    approval_method text,
    word_id text NOT NULL
);


--
-- Name: gloss_history; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.gloss_history (
    id integer NOT NULL,
    phrase_id integer NOT NULL,
    gloss text,
    state public.gloss_state,
    source public.gloss_source,
    updated_at timestamp with time zone NOT NULL,
    updated_by uuid
);


--
-- Name: gloss_history_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.gloss_history_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: gloss_history_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.gloss_history_id_seq OWNED BY public.gloss_history.id;


--
-- Name: glosses_sqlite_export; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.glosses_sqlite_export (
    language_id uuid NOT NULL,
    s3_key text NOT NULL,
    sha256 text NOT NULL,
    size bigint NOT NULL,
    updated_at timestamp with time zone NOT NULL
);


--
-- Name: job; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.job (
    id uuid NOT NULL,
    status public.job_status NOT NULL,
    payload jsonb,
    data jsonb,
    created_at timestamp with time zone NOT NULL,
    updated_at timestamp with time zone NOT NULL,
    type text,
    parent_job_id uuid
);


--
-- Name: language; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.language (
    id uuid DEFAULT public.generate_ulid() NOT NULL,
    code text NOT NULL,
    english_name text NOT NULL,
    font text DEFAULT 'Noto Sans'::text NOT NULL,
    translation_ids text[],
    text_direction public.text_direction DEFAULT 'ltr'::public.text_direction NOT NULL,
    reference_language_id uuid,
    local_name text NOT NULL,
    machine_gloss_strategy text DEFAULT 'google'::text NOT NULL
);


--
-- Name: language_member; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.language_member (
    language_id uuid NOT NULL,
    user_id uuid NOT NULL,
    invited_at timestamp with time zone NOT NULL
);


--
-- Name: language_member_role; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.language_member_role (
    user_id uuid NOT NULL,
    language_id uuid NOT NULL,
    role public.language_role NOT NULL
);


--
-- Name: phrase; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.phrase (
    id integer NOT NULL,
    language_id uuid NOT NULL,
    created_at timestamp with time zone NOT NULL,
    created_by uuid,
    deleted_at timestamp with time zone,
    deleted_by uuid
);


--
-- Name: phrase_word; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.phrase_word (
    phrase_id integer NOT NULL,
    word_id text NOT NULL
);


--
-- Name: language_progress; Type: MATERIALIZED VIEW; Schema: public; Owner: -
--

CREATE MATERIALIZED VIEW public.language_progress AS
 WITH data AS (
         SELECT ph.language_id AS id,
            (v.book_id >= 40) AS is_nt,
            count(*) AS count
           FROM ((((public.phrase ph
             JOIN public.phrase_word phw ON ((phw.phrase_id = ph.id)))
             JOIN public.word w ON ((w.id = phw.word_id)))
             JOIN public.verse v ON ((v.id = w.verse_id)))
             JOIN public.gloss g ON ((g.phrase_id = ph.id)))
          WHERE (ph.deleted_at IS NULL)
          GROUP BY ph.language_id, (v.book_id >= 40)
        ), ot_total AS (
         SELECT count(*) AS total
           FROM (public.word w
             JOIN public.verse v ON ((v.id = w.verse_id)))
          WHERE (v.book_id < 40)
        ), nt_total AS (
         SELECT count(*) AS total
           FROM (public.word w
             JOIN public.verse v ON ((v.id = w.verse_id)))
          WHERE (v.book_id >= 40)
        )
 SELECT l.code,
    ((COALESCE(nt_data.count, (0)::bigint))::double precision / ( SELECT (nt_total.total)::double precision AS total
           FROM nt_total)) AS nt_progress,
    ((COALESCE(ot_data.count, (0)::bigint))::double precision / ( SELECT (ot_total.total)::double precision AS total
           FROM ot_total)) AS ot_progress
   FROM ((public.language l
     LEFT JOIN data nt_data ON (((nt_data.id = l.id) AND (nt_data.is_nt = true))))
     LEFT JOIN data ot_data ON (((ot_data.id = l.id) AND (ot_data.is_nt = false))))
  WITH NO DATA;


--
-- Name: lemma; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.lemma (
    id text NOT NULL
);


--
-- Name: lemma_form; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.lemma_form (
    id text NOT NULL,
    grammar text NOT NULL,
    lemma_id text NOT NULL
);


--
-- Name: lemma_form_suggestion; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.lemma_form_suggestion (
    id integer NOT NULL,
    language_id uuid NOT NULL,
    form_id text NOT NULL,
    gloss text NOT NULL,
    count integer NOT NULL
);


--
-- Name: lemma_form_suggestion_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.lemma_form_suggestion_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: lemma_form_suggestion_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.lemma_form_suggestion_id_seq OWNED BY public.lemma_form_suggestion.id;


--
-- Name: lemma_resource; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.lemma_resource (
    lemma_id text NOT NULL,
    resource_code public.resource_code NOT NULL,
    content text NOT NULL
);


--
-- Name: machine_gloss; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.machine_gloss (
    word_id text NOT NULL,
    language_id uuid NOT NULL,
    gloss text,
    model_id integer NOT NULL,
    id integer NOT NULL
);


--
-- Name: machine_gloss_count; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.machine_gloss_count (
    id integer NOT NULL,
    language_id uuid NOT NULL,
    book_id integer NOT NULL,
    model_id integer NOT NULL,
    count integer NOT NULL,
    refreshed_at timestamp with time zone NOT NULL
);


--
-- Name: machine_gloss_count_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.machine_gloss_count ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.machine_gloss_count_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: machine_gloss_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.machine_gloss_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: machine_gloss_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.machine_gloss_id_seq OWNED BY public.machine_gloss.id;


--
-- Name: machine_gloss_model; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.machine_gloss_model (
    id integer CONSTRAINT machine_gloss_model_id_not_null1 NOT NULL,
    code text NOT NULL
);


--
-- Name: machine_gloss_model_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.machine_gloss_model_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: machine_gloss_model_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.machine_gloss_model_id_seq OWNED BY public.machine_gloss_model.id;


--
-- Name: phrase_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.phrase_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: phrase_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.phrase_id_seq OWNED BY public.phrase.id;


--
-- Name: recording; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.recording (
    id text NOT NULL,
    name text NOT NULL,
    testament text NOT NULL,
    CONSTRAINT recording_testament_check CHECK ((testament = ANY (ARRAY['OT'::text, 'NT'::text])))
);


--
-- Name: reset_password_token; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.reset_password_token (
    user_id uuid NOT NULL,
    token text NOT NULL,
    expires_at timestamp with time zone NOT NULL
);


--
-- Name: session; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.session (
    id text NOT NULL,
    user_id uuid NOT NULL,
    expires_at timestamp with time zone NOT NULL
);


--
-- Name: tracking_event; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.tracking_event (
    id uuid NOT NULL,
    type text NOT NULL,
    data jsonb NOT NULL,
    user_id uuid,
    language_id uuid,
    created_at timestamp with time zone
);


--
-- Name: translator_note; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.translator_note (
    author_id uuid NOT NULL,
    "timestamp" timestamp with time zone NOT NULL,
    content text NOT NULL,
    phrase_id integer NOT NULL
);


--
-- Name: user_email_verification; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.user_email_verification (
    user_id uuid NOT NULL,
    email text NOT NULL,
    token text NOT NULL,
    expires_at timestamp with time zone NOT NULL
);


--
-- Name: user_invitation; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.user_invitation (
    user_id uuid NOT NULL,
    token text NOT NULL,
    expires_at timestamp with time zone NOT NULL
);


--
-- Name: user_system_role; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.user_system_role (
    user_id uuid NOT NULL,
    role public.system_role NOT NULL
);


--
-- Name: users; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.users (
    id uuid DEFAULT public.generate_ulid() NOT NULL,
    name text,
    email_status public.email_status DEFAULT 'UNVERIFIED'::public.email_status NOT NULL,
    email text NOT NULL,
    hashed_password text,
    status public.user_status DEFAULT 'active'::public.user_status NOT NULL
);


--
-- Name: verse_audio_timing; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.verse_audio_timing (
    id integer NOT NULL,
    verse_id text NOT NULL,
    recording_id text NOT NULL,
    start double precision,
    "end" double precision
);


--
-- Name: verse_audio_timing_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.verse_audio_timing_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: verse_audio_timing_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.verse_audio_timing_id_seq OWNED BY public.verse_audio_timing.id;


--
-- Name: verse_commentary; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.verse_commentary (
    verse_id text NOT NULL,
    content text NOT NULL
);


--
-- Name: verse_question; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.verse_question (
    verse_id text NOT NULL,
    sort_order integer NOT NULL,
    question text NOT NULL,
    response text NOT NULL
);


--
-- Name: weekly_contribution_statistics; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.weekly_contribution_statistics (
    id integer NOT NULL,
    week timestamp with time zone NOT NULL,
    language_id uuid NOT NULL,
    user_id uuid NOT NULL,
    approved_count integer NOT NULL,
    revoked_count integer NOT NULL,
    edited_approved_count integer NOT NULL,
    edited_unapproved_count integer NOT NULL
);


--
-- Name: weekly_contribution_statistics_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.weekly_contribution_statistics_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: weekly_contribution_statistics_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.weekly_contribution_statistics_id_seq OWNED BY public.weekly_contribution_statistics.id;


--
-- Name: weekly_gloss_statistics; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.weekly_gloss_statistics (
    id integer NOT NULL,
    week timestamp with time zone NOT NULL,
    language_id uuid NOT NULL,
    book_id integer NOT NULL,
    user_id uuid,
    approved_count integer NOT NULL,
    unapproved_count integer NOT NULL
);


--
-- Name: weekly_gloss_statistics_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.weekly_gloss_statistics_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: weekly_gloss_statistics_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.weekly_gloss_statistics_id_seq OWNED BY public.weekly_gloss_statistics.id;


--
-- Name: word_lexicon; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.word_lexicon (
    word_id text NOT NULL,
    content text NOT NULL
);


--
-- Name: gloss_history id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.gloss_history ALTER COLUMN id SET DEFAULT nextval('public.gloss_history_id_seq'::regclass);


--
-- Name: lemma_form_suggestion id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lemma_form_suggestion ALTER COLUMN id SET DEFAULT nextval('public.lemma_form_suggestion_id_seq'::regclass);


--
-- Name: machine_gloss id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.machine_gloss ALTER COLUMN id SET DEFAULT nextval('public.machine_gloss_id_seq'::regclass);


--
-- Name: machine_gloss_model id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.machine_gloss_model ALTER COLUMN id SET DEFAULT nextval('public.machine_gloss_model_id_seq'::regclass);


--
-- Name: phrase id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.phrase ALTER COLUMN id SET DEFAULT nextval('public.phrase_id_seq'::regclass);


--
-- Name: verse_audio_timing id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.verse_audio_timing ALTER COLUMN id SET DEFAULT nextval('public.verse_audio_timing_id_seq'::regclass);


--
-- Name: weekly_contribution_statistics id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_contribution_statistics ALTER COLUMN id SET DEFAULT nextval('public.weekly_contribution_statistics_id_seq'::regclass);


--
-- Name: weekly_gloss_statistics id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_gloss_statistics ALTER COLUMN id SET DEFAULT nextval('public.weekly_gloss_statistics_id_seq'::regclass);


--
-- Name: ai_gloss_language ai_gloss_language_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_gloss_language
    ADD CONSTRAINT ai_gloss_language_pkey PRIMARY KEY (code);


--
-- Name: audio_book_export audio_book_export_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.audio_book_export
    ADD CONSTRAINT audio_book_export_pkey PRIMARY KEY (recording_id, book_id);


--
-- Name: book_completion book_completion_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.book_completion
    ADD CONSTRAINT book_completion_pkey PRIMARY KEY (id);


--
-- Name: book_completion_progress book_completion_progress_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.book_completion_progress
    ADD CONSTRAINT book_completion_progress_pkey PRIMARY KEY (id);


--
-- Name: book book_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.book
    ADD CONSTRAINT book_pkey PRIMARY KEY (id);


--
-- Name: footnote footnote_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.footnote
    ADD CONSTRAINT footnote_pkey PRIMARY KEY (phrase_id);


--
-- Name: gloss_event gloss_event_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.gloss_event
    ADD CONSTRAINT gloss_event_pkey PRIMARY KEY (id);


--
-- Name: gloss_history gloss_history_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.gloss_history
    ADD CONSTRAINT gloss_history_pkey PRIMARY KEY (id);


--
-- Name: gloss gloss_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.gloss
    ADD CONSTRAINT gloss_pkey PRIMARY KEY (phrase_id);


--
-- Name: glosses_sqlite_export glosses_sqlite_export_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.glosses_sqlite_export
    ADD CONSTRAINT glosses_sqlite_export_pkey PRIMARY KEY (language_id);


--
-- Name: job job_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.job
    ADD CONSTRAINT job_pkey PRIMARY KEY (id);


--
-- Name: language_member language_member_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.language_member
    ADD CONSTRAINT language_member_pkey PRIMARY KEY (language_id, user_id);


--
-- Name: language_member_role language_member_role_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.language_member_role
    ADD CONSTRAINT language_member_role_pkey PRIMARY KEY (language_id, user_id, role);


--
-- Name: language language_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.language
    ADD CONSTRAINT language_pkey PRIMARY KEY (id);


--
-- Name: lemma_form lemma_form_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lemma_form
    ADD CONSTRAINT lemma_form_pkey PRIMARY KEY (id);


--
-- Name: lemma_form_suggestion lemma_form_suggestion_language_id_form_id_gloss_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lemma_form_suggestion
    ADD CONSTRAINT lemma_form_suggestion_language_id_form_id_gloss_key UNIQUE (language_id, form_id, gloss);


--
-- Name: lemma_form_suggestion lemma_form_suggestion_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lemma_form_suggestion
    ADD CONSTRAINT lemma_form_suggestion_pkey PRIMARY KEY (id);


--
-- Name: lemma lemma_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lemma
    ADD CONSTRAINT lemma_pkey PRIMARY KEY (id);


--
-- Name: lemma_resource lemma_resource_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lemma_resource
    ADD CONSTRAINT lemma_resource_pkey PRIMARY KEY (lemma_id, resource_code);


--
-- Name: machine_gloss_count machine_gloss_count_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.machine_gloss_count
    ADD CONSTRAINT machine_gloss_count_pkey PRIMARY KEY (id);


--
-- Name: machine_gloss_model machine_gloss_model_code_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.machine_gloss_model
    ADD CONSTRAINT machine_gloss_model_code_key UNIQUE (code);


--
-- Name: machine_gloss_model machine_gloss_model_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.machine_gloss_model
    ADD CONSTRAINT machine_gloss_model_pkey PRIMARY KEY (id);


--
-- Name: machine_gloss machine_gloss_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.machine_gloss
    ADD CONSTRAINT machine_gloss_pkey PRIMARY KEY (id);


--
-- Name: phrase phrase_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.phrase
    ADD CONSTRAINT phrase_pkey PRIMARY KEY (id);


--
-- Name: phrase_word phrase_word_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.phrase_word
    ADD CONSTRAINT phrase_word_pkey PRIMARY KEY (phrase_id, word_id);


--
-- Name: recording recording_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.recording
    ADD CONSTRAINT recording_pkey PRIMARY KEY (id);


--
-- Name: reset_password_token reset_password_token_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.reset_password_token
    ADD CONSTRAINT reset_password_token_pkey PRIMARY KEY (token);


--
-- Name: session session_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.session
    ADD CONSTRAINT session_pkey PRIMARY KEY (id);


--
-- Name: tracking_event tracking_event_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tracking_event
    ADD CONSTRAINT tracking_event_pkey PRIMARY KEY (id);


--
-- Name: translator_note translator_note_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.translator_note
    ADD CONSTRAINT translator_note_pkey PRIMARY KEY (phrase_id);


--
-- Name: user_email_verification user_email_verification_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_email_verification
    ADD CONSTRAINT user_email_verification_pkey PRIMARY KEY (token);


--
-- Name: user_invitation user_invitation_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_invitation
    ADD CONSTRAINT user_invitation_pkey PRIMARY KEY (token);


--
-- Name: user_system_role user_system_role_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_system_role
    ADD CONSTRAINT user_system_role_pkey PRIMARY KEY (user_id, role);


--
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (id);


--
-- Name: verse_audio_timing verse_audio_timing_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.verse_audio_timing
    ADD CONSTRAINT verse_audio_timing_pkey PRIMARY KEY (id);


--
-- Name: verse_audio_timing verse_audio_timing_verse_id_recording_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.verse_audio_timing
    ADD CONSTRAINT verse_audio_timing_verse_id_recording_id_key UNIQUE (verse_id, recording_id);


--
-- Name: verse_commentary verse_commentary_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.verse_commentary
    ADD CONSTRAINT verse_commentary_pkey PRIMARY KEY (verse_id);


--
-- Name: verse verse_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.verse
    ADD CONSTRAINT verse_pkey PRIMARY KEY (id);


--
-- Name: verse_question verse_question_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.verse_question
    ADD CONSTRAINT verse_question_pkey PRIMARY KEY (verse_id, sort_order);


--
-- Name: weekly_contribution_statistics weekly_contribution_statistics_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_contribution_statistics
    ADD CONSTRAINT weekly_contribution_statistics_pkey PRIMARY KEY (id);


--
-- Name: weekly_contribution_statistics weekly_contribution_statistics_week_language_id_user_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_contribution_statistics
    ADD CONSTRAINT weekly_contribution_statistics_week_language_id_user_id_key UNIQUE (week, language_id, user_id);


--
-- Name: weekly_gloss_statistics weekly_gloss_statistics_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_gloss_statistics
    ADD CONSTRAINT weekly_gloss_statistics_pkey PRIMARY KEY (id);


--
-- Name: weekly_gloss_statistics weekly_gloss_statistics_week_language_id_book_id_user_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_gloss_statistics
    ADD CONSTRAINT weekly_gloss_statistics_week_language_id_book_id_user_id_key UNIQUE (week, language_id, book_id, user_id);


--
-- Name: word_lexicon word_lexicon_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.word_lexicon
    ADD CONSTRAINT word_lexicon_pkey PRIMARY KEY (word_id);


--
-- Name: word word_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.word
    ADD CONSTRAINT word_pkey PRIMARY KEY (id);


--
-- Name: book_completion_progress_unique_null_user; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX book_completion_progress_unique_null_user ON public.book_completion_progress USING btree (language_id, book_id) WHERE (user_id IS NULL);


--
-- Name: book_completion_progress_unique_with_user; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX book_completion_progress_unique_with_user ON public.book_completion_progress USING btree (language_id, book_id, user_id) WHERE (user_id IS NOT NULL);


--
-- Name: book_completion_unique; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX book_completion_unique ON public.book_completion USING btree (language_id, book_id);


--
-- Name: book_name_key; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX book_name_key ON public.book USING btree (name);


--
-- Name: book_word_map_book_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX book_word_map_book_id ON public.book_word_map USING btree (book_id);


--
-- Name: book_word_map_word_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX book_word_map_word_id ON public.book_word_map USING btree (word_id);


--
-- Name: footnote_phrase_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX footnote_phrase_id_idx ON public.footnote USING btree (phrase_id);


--
-- Name: gloss_phrase_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX gloss_phrase_id_idx ON public.gloss USING btree (phrase_id);


--
-- Name: idx_machine_gloss_language_word; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_machine_gloss_language_word ON public.machine_gloss USING btree (language_id, word_id, model_id);


--
-- Name: job_parent_job_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX job_parent_job_id ON public.job USING btree (parent_job_id) WHERE (parent_job_id IS NOT NULL);


--
-- Name: language_code_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX language_code_idx ON public.language USING btree (code);


--
-- Name: lemma_form_lemma_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX lemma_form_lemma_id_idx ON public.lemma_form USING btree (lemma_id);


--
-- Name: lemma_resource_lemma_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX lemma_resource_lemma_id_idx ON public.lemma_resource USING btree (lemma_id);


--
-- Name: machine_gloss_count_unique; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX machine_gloss_count_unique ON public.machine_gloss_count USING btree (language_id, book_id, model_id);


--
-- Name: phrase_language_id_deleted_at_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX phrase_language_id_deleted_at_idx ON public.phrase USING btree (language_id, deleted_at) WHERE (deleted_at IS NULL);


--
-- Name: phrase_language_id_partial; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX phrase_language_id_partial ON public.phrase USING btree (language_id, id) WHERE (deleted_at IS NULL);


--
-- Name: phrase_word_phrase_id_word_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX phrase_word_phrase_id_word_id ON public.phrase_word USING btree (phrase_id, word_id);


--
-- Name: phrase_word_word_id_phrase_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX phrase_word_word_id_phrase_id_idx ON public.phrase_word USING btree (word_id, phrase_id);


--
-- Name: session_id_key; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX session_id_key ON public.session USING btree (id);


--
-- Name: session_user_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX session_user_id_idx ON public.session USING btree (user_id);


--
-- Name: translator_note_phrase_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX translator_note_phrase_id_idx ON public.translator_note USING btree (phrase_id);


--
-- Name: user_email_key; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX user_email_key ON public.users USING btree (email);


--
-- Name: user_email_verification_token_key; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX user_email_verification_token_key ON public.user_email_verification USING btree (token);


--
-- Name: verse_book_id_chapter_number_key; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX verse_book_id_chapter_number_key ON public.verse USING btree (book_id, chapter, number);


--
-- Name: word_form_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX word_form_id_idx ON public.word USING btree (form_id);


--
-- Name: word_verse_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX word_verse_id_idx ON public.word USING btree (verse_id);


--
-- Name: gloss decrement_suggestion; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER decrement_suggestion AFTER DELETE OR UPDATE OF gloss, state ON public.gloss FOR EACH ROW EXECUTE FUNCTION public.decrement_suggestion();


--
-- Name: phrase decrement_suggestion; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER decrement_suggestion AFTER UPDATE OF deleted_at ON public.phrase FOR EACH ROW EXECUTE FUNCTION public.decrement_suggestion_after_phrase_delete();


--
-- Name: gloss gloss_audit; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER gloss_audit AFTER DELETE OR UPDATE ON public.gloss FOR EACH ROW EXECUTE FUNCTION public.gloss_audit();


--
-- Name: gloss increment_suggestion; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER increment_suggestion AFTER INSERT OR UPDATE OF gloss, state ON public.gloss FOR EACH ROW EXECUTE FUNCTION public.increment_suggestion();


--
-- Name: audio_book_export audio_book_export_book_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.audio_book_export
    ADD CONSTRAINT audio_book_export_book_id_fkey FOREIGN KEY (book_id) REFERENCES public.book(id) ON DELETE CASCADE;


--
-- Name: audio_book_export audio_book_export_recording_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.audio_book_export
    ADD CONSTRAINT audio_book_export_recording_id_fkey FOREIGN KEY (recording_id) REFERENCES public.recording(id) ON DELETE CASCADE;


--
-- Name: book_completion book_completion_book_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.book_completion
    ADD CONSTRAINT book_completion_book_id_fkey FOREIGN KEY (book_id) REFERENCES public.book(id);


--
-- Name: book_completion book_completion_language_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.book_completion
    ADD CONSTRAINT book_completion_language_id_fkey FOREIGN KEY (language_id) REFERENCES public.language(id);


--
-- Name: book_completion_progress book_completion_progress_book_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.book_completion_progress
    ADD CONSTRAINT book_completion_progress_book_id_fkey FOREIGN KEY (book_id) REFERENCES public.book(id);


--
-- Name: book_completion_progress book_completion_progress_language_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.book_completion_progress
    ADD CONSTRAINT book_completion_progress_language_id_fkey FOREIGN KEY (language_id) REFERENCES public.language(id);


--
-- Name: book_completion_progress book_completion_progress_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.book_completion_progress
    ADD CONSTRAINT book_completion_progress_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: footnote footnote_author_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.footnote
    ADD CONSTRAINT footnote_author_id_fkey FOREIGN KEY (author_id) REFERENCES public.users(id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: footnote footnote_phrase_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.footnote
    ADD CONSTRAINT footnote_phrase_id_fkey FOREIGN KEY (phrase_id) REFERENCES public.phrase(id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: gloss_event gloss_event_language_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.gloss_event
    ADD CONSTRAINT gloss_event_language_id_fkey FOREIGN KEY (language_id) REFERENCES public.language(id);


--
-- Name: gloss_event gloss_event_phrase_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.gloss_event
    ADD CONSTRAINT gloss_event_phrase_id_fkey FOREIGN KEY (phrase_id) REFERENCES public.phrase(id);


--
-- Name: gloss_event gloss_event_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.gloss_event
    ADD CONSTRAINT gloss_event_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: gloss_event gloss_event_word_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.gloss_event
    ADD CONSTRAINT gloss_event_word_id_fkey FOREIGN KEY (word_id) REFERENCES public.word(id);


--
-- Name: gloss_history gloss_history_phrase_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.gloss_history
    ADD CONSTRAINT gloss_history_phrase_id_fkey FOREIGN KEY (phrase_id) REFERENCES public.phrase(id);


--
-- Name: gloss gloss_phrase_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.gloss
    ADD CONSTRAINT gloss_phrase_id_fkey FOREIGN KEY (phrase_id) REFERENCES public.phrase(id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: gloss gloss_updated_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.gloss
    ADD CONSTRAINT gloss_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.users(id);


--
-- Name: glosses_sqlite_export glosses_sqlite_export_language_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.glosses_sqlite_export
    ADD CONSTRAINT glosses_sqlite_export_language_id_fkey FOREIGN KEY (language_id) REFERENCES public.language(id) ON DELETE CASCADE;


--
-- Name: job job_parent_job_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.job
    ADD CONSTRAINT job_parent_job_id_fkey FOREIGN KEY (parent_job_id) REFERENCES public.job(id);


--
-- Name: language_member language_member_language_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.language_member
    ADD CONSTRAINT language_member_language_id_fkey FOREIGN KEY (language_id) REFERENCES public.language(id);


--
-- Name: language_member_role language_member_role_language_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.language_member_role
    ADD CONSTRAINT language_member_role_language_id_fkey FOREIGN KEY (language_id) REFERENCES public.language(id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: language_member_role language_member_role_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.language_member_role
    ADD CONSTRAINT language_member_role_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: language_member language_member_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.language_member
    ADD CONSTRAINT language_member_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: language language_reference_language_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.language
    ADD CONSTRAINT language_reference_language_id_fkey FOREIGN KEY (reference_language_id) REFERENCES public.language(id);


--
-- Name: lemma_form lemma_form_lemma_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lemma_form
    ADD CONSTRAINT lemma_form_lemma_id_fkey FOREIGN KEY (lemma_id) REFERENCES public.lemma(id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: lemma_form_suggestion lemma_form_suggestion_form_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lemma_form_suggestion
    ADD CONSTRAINT lemma_form_suggestion_form_id_fkey FOREIGN KEY (form_id) REFERENCES public.lemma_form(id);


--
-- Name: lemma_form_suggestion lemma_form_suggestion_language_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lemma_form_suggestion
    ADD CONSTRAINT lemma_form_suggestion_language_id_fkey FOREIGN KEY (language_id) REFERENCES public.language(id);


--
-- Name: machine_gloss_count machine_gloss_count_book_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.machine_gloss_count
    ADD CONSTRAINT machine_gloss_count_book_id_fkey FOREIGN KEY (book_id) REFERENCES public.book(id);


--
-- Name: machine_gloss_count machine_gloss_count_language_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.machine_gloss_count
    ADD CONSTRAINT machine_gloss_count_language_id_fkey FOREIGN KEY (language_id) REFERENCES public.language(id);


--
-- Name: machine_gloss_count machine_gloss_count_model_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.machine_gloss_count
    ADD CONSTRAINT machine_gloss_count_model_id_fkey FOREIGN KEY (model_id) REFERENCES public.machine_gloss_model(id);


--
-- Name: machine_gloss machine_gloss_language_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.machine_gloss
    ADD CONSTRAINT machine_gloss_language_id_fkey FOREIGN KEY (language_id) REFERENCES public.language(id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: machine_gloss machine_gloss_model_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.machine_gloss
    ADD CONSTRAINT machine_gloss_model_id_fkey FOREIGN KEY (model_id) REFERENCES public.machine_gloss_model(id);


--
-- Name: machine_gloss machine_gloss_word_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.machine_gloss
    ADD CONSTRAINT machine_gloss_word_id_fkey FOREIGN KEY (word_id) REFERENCES public.word(id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: phrase phrase_created_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.phrase
    ADD CONSTRAINT phrase_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.users(id) ON UPDATE CASCADE ON DELETE SET NULL;


--
-- Name: phrase phrase_deleted_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.phrase
    ADD CONSTRAINT phrase_deleted_by_fkey FOREIGN KEY (deleted_by) REFERENCES public.users(id) ON UPDATE CASCADE ON DELETE SET NULL;


--
-- Name: phrase phrase_language_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.phrase
    ADD CONSTRAINT phrase_language_id_fkey FOREIGN KEY (language_id) REFERENCES public.language(id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: phrase_word phrase_word_phrase_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.phrase_word
    ADD CONSTRAINT phrase_word_phrase_id_fkey FOREIGN KEY (phrase_id) REFERENCES public.phrase(id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: phrase_word phrase_word_word_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.phrase_word
    ADD CONSTRAINT phrase_word_word_id_fkey FOREIGN KEY (word_id) REFERENCES public.word(id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: reset_password_token reset_password_token_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.reset_password_token
    ADD CONSTRAINT reset_password_token_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: session session_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.session
    ADD CONSTRAINT session_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: translator_note translator_note_author_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.translator_note
    ADD CONSTRAINT translator_note_author_id_fkey FOREIGN KEY (author_id) REFERENCES public.users(id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: translator_note translator_note_phase_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.translator_note
    ADD CONSTRAINT translator_note_phase_id_fkey FOREIGN KEY (phrase_id) REFERENCES public.phrase(id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: user_email_verification user_email_verification_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_email_verification
    ADD CONSTRAINT user_email_verification_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: user_invitation user_invitation_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_invitation
    ADD CONSTRAINT user_invitation_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: user_system_role user_system_role_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_system_role
    ADD CONSTRAINT user_system_role_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: verse_audio_timing verse_audio_timing_recording_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.verse_audio_timing
    ADD CONSTRAINT verse_audio_timing_recording_id_fkey FOREIGN KEY (recording_id) REFERENCES public.recording(id);


--
-- Name: verse verse_book_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.verse
    ADD CONSTRAINT verse_book_id_fkey FOREIGN KEY (book_id) REFERENCES public.book(id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: verse_commentary verse_commentary_verse_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.verse_commentary
    ADD CONSTRAINT verse_commentary_verse_id_fkey FOREIGN KEY (verse_id) REFERENCES public.verse(id);


--
-- Name: verse_question verse_question_verse_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.verse_question
    ADD CONSTRAINT verse_question_verse_id_fkey FOREIGN KEY (verse_id) REFERENCES public.verse(id);


--
-- Name: weekly_contribution_statistics weekly_contribution_statistics_language_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_contribution_statistics
    ADD CONSTRAINT weekly_contribution_statistics_language_id_fkey FOREIGN KEY (language_id) REFERENCES public.language(id);


--
-- Name: weekly_contribution_statistics weekly_contribution_statistics_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_contribution_statistics
    ADD CONSTRAINT weekly_contribution_statistics_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: weekly_gloss_statistics weekly_gloss_statistics_book_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_gloss_statistics
    ADD CONSTRAINT weekly_gloss_statistics_book_id_fkey FOREIGN KEY (book_id) REFERENCES public.book(id);


--
-- Name: weekly_gloss_statistics weekly_gloss_statistics_language_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_gloss_statistics
    ADD CONSTRAINT weekly_gloss_statistics_language_id_fkey FOREIGN KEY (language_id) REFERENCES public.language(id);


--
-- Name: weekly_gloss_statistics weekly_gloss_statistics_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_gloss_statistics
    ADD CONSTRAINT weekly_gloss_statistics_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: word word_form_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.word
    ADD CONSTRAINT word_form_id_fkey FOREIGN KEY (form_id) REFERENCES public.lemma_form(id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: word_lexicon word_lexicon_word_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.word_lexicon
    ADD CONSTRAINT word_lexicon_word_id_fkey FOREIGN KEY (word_id) REFERENCES public.word(id);


--
-- Name: word word_verse_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.word
    ADD CONSTRAINT word_verse_id_fkey FOREIGN KEY (verse_id) REFERENCES public.verse(id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- PostgreSQL database dump complete
--

\unrestrict 1NhQ6dr5BCmCqZL3C7pcdQ68FMFeBoyIpVb2nCTTVh9kr3UhVNO2eBjEBIjDQ0S

