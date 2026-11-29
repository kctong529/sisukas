-- #197 canonical pre-0006 baseline: fresh provisioning ONLY.
-- Generated from reviewed Production public schema, pre-0006.
-- Requires Supabase-compatible auth.uid() and authenticated role.
-- Do not replay this DDL against an existing application database.

--
-- PostgreSQL database dump
--


-- Dumped from database version 17.6
-- Dumped by pg_dump version 17.11 (Homebrew)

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

CREATE SCHEMA IF NOT EXISTS public;


--
-- Name: SCHEMA public; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON SCHEMA public IS 'standard public schema';


--
-- Name: enforce_exactly_one_active_plan(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.enforce_exactly_one_active_plan() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
declare
  v_user_id text;
  v_total int;
  v_active int;
begin
  -- Identify affected user
  v_user_id := coalesce(new.user_id, old.user_id);

  -- Total plans for user
  select count(*) into v_total
  from public.plans
  where user_id = v_user_id;

  -- If user has no plans, invariant does not apply
  if v_total = 0 then
    return null;
  end if;

  -- Active plans for user
  select count(*) into v_active
  from public.plans
  where user_id = v_user_id
    and is_active = true;

  -- Must be EXACTLY one
  if v_active <> 1 then
    raise exception
      using
        errcode = '23514',
        message = format(
          'plans invariant violated for user %s: expected exactly 1 active plan (found %s)',
          v_user_id, v_active
        );
  end if;

  return null;
end;
$$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: account; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.account (
    id text NOT NULL,
    account_id text NOT NULL,
    provider_id text NOT NULL,
    user_id text NOT NULL,
    access_token text,
    refresh_token text,
    id_token text,
    access_token_expires_at timestamp without time zone,
    refresh_token_expires_at timestamp without time zone,
    scope text,
    password text,
    created_at timestamp without time zone DEFAULT now() NOT NULL,
    updated_at timestamp without time zone NOT NULL
);


--
-- Name: calendar_hidden_groups; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.calendar_hidden_groups (
    plan_id uuid NOT NULL,
    course_offering_id character varying(100) NOT NULL,
    study_group_id text NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT calendar_hidden_groups_group_size CHECK (((octet_length(study_group_id) >= 1) AND (octet_length(study_group_id) <= 1024))),
    CONSTRAINT calendar_hidden_groups_offering_nonempty CHECK ((length((course_offering_id)::text) > 0))
);


--
-- Name: calendar_occurrence_overrides; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.calendar_occurrence_overrides (
    plan_id uuid NOT NULL,
    course_offering_id character varying(100) NOT NULL,
    study_group_id text NOT NULL,
    occurrence_key_version smallint DEFAULT 1 NOT NULL,
    occurrence_key text NOT NULL,
    occurrence_key_hash character varying(64) NOT NULL,
    visibility text NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT calendar_occurrence_group_size CHECK (((octet_length(study_group_id) >= 1) AND (octet_length(study_group_id) <= 1024))),
    CONSTRAINT calendar_occurrence_hash_format CHECK (((occurrence_key_hash)::text ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT calendar_occurrence_hash_matches_key CHECK (((occurrence_key_hash)::text = encode(sha256(convert_to(occurrence_key, 'UTF8'::name)), 'hex'::text))),
    CONSTRAINT calendar_occurrence_key_size CHECK (((octet_length(occurrence_key) >= 1) AND (octet_length(occurrence_key) <= 65536))),
    CONSTRAINT calendar_occurrence_key_version_supported CHECK ((occurrence_key_version = 1)),
    CONSTRAINT calendar_occurrence_offering_nonempty CHECK ((length((course_offering_id)::text) > 0)),
    CONSTRAINT calendar_occurrence_visibility_valid CHECK ((visibility = ANY (ARRAY['visible'::text, 'hidden'::text])))
);


--
-- Name: course_grades; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.course_grades (
    user_id text NOT NULL,
    course_unit_id text NOT NULL,
    grade integer NOT NULL,
    created_at timestamp without time zone DEFAULT now() NOT NULL,
    updated_at timestamp without time zone DEFAULT now() NOT NULL
);


--
-- Name: course_snapshots; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.course_snapshots (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    course_code character varying(50) NOT NULL,
    course_id character varying(50) NOT NULL,
    course_unit_id character varying(50),
    start_date date,
    end_date date,
    payload jsonb NOT NULL,
    snapshot_hash character varying(80) NOT NULL,
    resolver_status character varying(32) DEFAULT 'ok'::character varying NOT NULL,
    source character varying(32) DEFAULT 'user_request'::character varying NOT NULL,
    requested_count integer DEFAULT 1 NOT NULL,
    first_requested_at timestamp without time zone DEFAULT now() NOT NULL,
    last_requested_at timestamp without time zone DEFAULT now() NOT NULL,
    expires_at timestamp without time zone,
    created_at timestamp without time zone DEFAULT now() NOT NULL,
    updated_at timestamp without time zone DEFAULT now() NOT NULL
);


--
-- Name: favourites; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.favourites (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id text NOT NULL,
    course_id character varying(50) NOT NULL,
    notes text,
    added_at timestamp without time zone DEFAULT now() NOT NULL
);


--
-- Name: feedback; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.feedback (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id text NOT NULL,
    course_id character varying(50) NOT NULL,
    rating character varying(1),
    comment text,
    created_at timestamp without time zone DEFAULT now() NOT NULL,
    updated_at timestamp without time zone DEFAULT now() NOT NULL
);


--
-- Name: plan_instances; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.plan_instances (
    plan_id uuid NOT NULL,
    instance_id character varying(100) NOT NULL,
    added_at timestamp without time zone DEFAULT now() NOT NULL
);


--
-- Name: plans; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.plans (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id text NOT NULL,
    name character varying(255) NOT NULL,
    is_active boolean DEFAULT false NOT NULL,
    created_at timestamp without time zone DEFAULT now() NOT NULL,
    updated_at timestamp without time zone DEFAULT now() NOT NULL
);


--
-- Name: session; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.session (
    id text NOT NULL,
    expires_at timestamp without time zone NOT NULL,
    token text NOT NULL,
    created_at timestamp without time zone DEFAULT now() NOT NULL,
    updated_at timestamp without time zone NOT NULL,
    ip_address text,
    user_agent text,
    user_id text NOT NULL
);


--
-- Name: user; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public."user" (
    id text NOT NULL,
    name text NOT NULL,
    email text NOT NULL,
    email_verified boolean DEFAULT false NOT NULL,
    image text,
    created_at timestamp without time zone DEFAULT now() NOT NULL,
    updated_at timestamp without time zone DEFAULT now() NOT NULL
);


--
-- Name: verification; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.verification (
    id text NOT NULL,
    identifier text NOT NULL,
    value text NOT NULL,
    expires_at timestamp without time zone NOT NULL,
    created_at timestamp without time zone DEFAULT now() NOT NULL,
    updated_at timestamp without time zone DEFAULT now() NOT NULL
);


--
-- Name: account account_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.account
    ADD CONSTRAINT account_pkey PRIMARY KEY (id);


--
-- Name: calendar_hidden_groups calendar_hidden_groups_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calendar_hidden_groups
    ADD CONSTRAINT calendar_hidden_groups_pkey PRIMARY KEY (plan_id, course_offering_id, study_group_id);


--
-- Name: calendar_occurrence_overrides calendar_occurrence_overrides_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calendar_occurrence_overrides
    ADD CONSTRAINT calendar_occurrence_overrides_pkey PRIMARY KEY (plan_id, course_offering_id, study_group_id, occurrence_key_version, occurrence_key_hash);


--
-- Name: course_grades course_grades_user_id_course_unit_id_pk; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.course_grades
    ADD CONSTRAINT course_grades_user_id_course_unit_id_pk PRIMARY KEY (user_id, course_unit_id);


--
-- Name: course_snapshots course_snapshots_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.course_snapshots
    ADD CONSTRAINT course_snapshots_pkey PRIMARY KEY (id);


--
-- Name: favourites favourites_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.favourites
    ADD CONSTRAINT favourites_pkey PRIMARY KEY (id);


--
-- Name: feedback feedback_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.feedback
    ADD CONSTRAINT feedback_pkey PRIMARY KEY (id);


--
-- Name: plan_instances plan_instances_plan_id_instance_id_pk; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.plan_instances
    ADD CONSTRAINT plan_instances_plan_id_instance_id_pk PRIMARY KEY (plan_id, instance_id);


--
-- Name: plans plans_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.plans
    ADD CONSTRAINT plans_pkey PRIMARY KEY (id);


--
-- Name: session session_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.session
    ADD CONSTRAINT session_pkey PRIMARY KEY (id);


--
-- Name: session session_token_unique; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.session
    ADD CONSTRAINT session_token_unique UNIQUE (token);


--
-- Name: user user_email_unique; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."user"
    ADD CONSTRAINT user_email_unique UNIQUE (email);


--
-- Name: user user_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."user"
    ADD CONSTRAINT user_pkey PRIMARY KEY (id);


--
-- Name: verification verification_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.verification
    ADD CONSTRAINT verification_pkey PRIMARY KEY (id);


--
-- Name: account_userId_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX "account_userId_idx" ON public.account USING btree (user_id);


--
-- Name: course_grades_userId_courseUnitId_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX "course_grades_userId_courseUnitId_idx" ON public.course_grades USING btree (user_id, course_unit_id);


--
-- Name: course_grades_userId_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX "course_grades_userId_idx" ON public.course_grades USING btree (user_id);


--
-- Name: course_snapshots_code_cur_uniq; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX course_snapshots_code_cur_uniq ON public.course_snapshots USING btree (course_code, course_id);


--
-- Name: course_snapshots_courseCode_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX "course_snapshots_courseCode_idx" ON public.course_snapshots USING btree (course_code);


--
-- Name: course_snapshots_expiresAt_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX "course_snapshots_expiresAt_idx" ON public.course_snapshots USING btree (expires_at);


--
-- Name: favourites_userId_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX "favourites_userId_idx" ON public.favourites USING btree (user_id);


--
-- Name: favourites_user_course_uniq; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX favourites_user_course_uniq ON public.favourites USING btree (user_id, course_id);


--
-- Name: plans_one_active_per_user; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX plans_one_active_per_user ON public.plans USING btree (user_id) WHERE (is_active = true);


--
-- Name: plans_userId_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX "plans_userId_idx" ON public.plans USING btree (user_id);


--
-- Name: plans_userId_isActive_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX "plans_userId_isActive_idx" ON public.plans USING btree (user_id, is_active);


--
-- Name: session_userId_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX "session_userId_idx" ON public.session USING btree (user_id);


--
-- Name: verification_identifier_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX verification_identifier_idx ON public.verification USING btree (identifier);


--
-- Name: plans plans_exactly_one_active_per_user; Type: TRIGGER; Schema: public; Owner: -
--

CREATE CONSTRAINT TRIGGER plans_exactly_one_active_per_user AFTER INSERT OR DELETE OR UPDATE ON public.plans DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION public.enforce_exactly_one_active_plan();


--
-- Name: account account_user_id_user_id_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.account
    ADD CONSTRAINT account_user_id_user_id_fk FOREIGN KEY (user_id) REFERENCES public."user"(id) ON DELETE CASCADE;


--
-- Name: calendar_hidden_groups calendar_hidden_groups_plan_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calendar_hidden_groups
    ADD CONSTRAINT calendar_hidden_groups_plan_id_fkey FOREIGN KEY (plan_id) REFERENCES public.plans(id) ON DELETE CASCADE;


--
-- Name: calendar_occurrence_overrides calendar_occurrence_overrides_plan_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calendar_occurrence_overrides
    ADD CONSTRAINT calendar_occurrence_overrides_plan_id_fkey FOREIGN KEY (plan_id) REFERENCES public.plans(id) ON DELETE CASCADE;


--
-- Name: course_grades course_grades_user_id_user_id_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.course_grades
    ADD CONSTRAINT course_grades_user_id_user_id_fk FOREIGN KEY (user_id) REFERENCES public."user"(id) ON DELETE CASCADE;


--
-- Name: favourites favourites_user_id_user_id_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.favourites
    ADD CONSTRAINT favourites_user_id_user_id_fk FOREIGN KEY (user_id) REFERENCES public."user"(id) ON DELETE CASCADE;


--
-- Name: feedback feedback_user_id_user_id_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.feedback
    ADD CONSTRAINT feedback_user_id_user_id_fk FOREIGN KEY (user_id) REFERENCES public."user"(id) ON DELETE CASCADE;


--
-- Name: plan_instances plan_instances_plan_id_plans_id_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.plan_instances
    ADD CONSTRAINT plan_instances_plan_id_plans_id_fk FOREIGN KEY (plan_id) REFERENCES public.plans(id) ON DELETE CASCADE;


--
-- Name: plans plans_user_id_user_id_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.plans
    ADD CONSTRAINT plans_user_id_user_id_fk FOREIGN KEY (user_id) REFERENCES public."user"(id) ON DELETE CASCADE;


--
-- Name: session session_user_id_user_id_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.session
    ADD CONSTRAINT session_user_id_user_id_fk FOREIGN KEY (user_id) REFERENCES public."user"(id) ON DELETE CASCADE;


--
-- Name: account; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.account ENABLE ROW LEVEL SECURITY;

--
-- Name: account account_delete_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY account_delete_own ON public.account FOR DELETE TO authenticated USING ((user_id = (auth.uid())::text));


--
-- Name: account account_insert_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY account_insert_own ON public.account FOR INSERT TO authenticated WITH CHECK ((user_id = (auth.uid())::text));


--
-- Name: account account_select_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY account_select_own ON public.account FOR SELECT TO authenticated USING ((user_id = (auth.uid())::text));


--
-- Name: account account_update_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY account_update_own ON public.account FOR UPDATE TO authenticated USING ((user_id = (auth.uid())::text)) WITH CHECK ((user_id = (auth.uid())::text));


--
-- Name: calendar_hidden_groups; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.calendar_hidden_groups ENABLE ROW LEVEL SECURITY;

--
-- Name: calendar_hidden_groups calendar_hidden_groups_delete_via_plan; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY calendar_hidden_groups_delete_via_plan ON public.calendar_hidden_groups FOR DELETE TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.plans p
  WHERE ((p.id = calendar_hidden_groups.plan_id) AND (p.user_id = (( SELECT auth.uid() AS uid))::text)))));


--
-- Name: calendar_hidden_groups calendar_hidden_groups_insert_via_plan; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY calendar_hidden_groups_insert_via_plan ON public.calendar_hidden_groups FOR INSERT TO authenticated WITH CHECK ((EXISTS ( SELECT 1
   FROM public.plans p
  WHERE ((p.id = calendar_hidden_groups.plan_id) AND (p.user_id = (( SELECT auth.uid() AS uid))::text)))));


--
-- Name: calendar_hidden_groups calendar_hidden_groups_select_via_plan; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY calendar_hidden_groups_select_via_plan ON public.calendar_hidden_groups FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.plans p
  WHERE ((p.id = calendar_hidden_groups.plan_id) AND (p.user_id = (( SELECT auth.uid() AS uid))::text)))));


--
-- Name: calendar_hidden_groups calendar_hidden_groups_update_via_plan; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY calendar_hidden_groups_update_via_plan ON public.calendar_hidden_groups FOR UPDATE TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.plans p
  WHERE ((p.id = calendar_hidden_groups.plan_id) AND (p.user_id = (( SELECT auth.uid() AS uid))::text))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM public.plans p
  WHERE ((p.id = calendar_hidden_groups.plan_id) AND (p.user_id = (( SELECT auth.uid() AS uid))::text)))));


--
-- Name: calendar_occurrence_overrides calendar_occurrence_delete_via_plan; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY calendar_occurrence_delete_via_plan ON public.calendar_occurrence_overrides FOR DELETE TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.plans p
  WHERE ((p.id = calendar_occurrence_overrides.plan_id) AND (p.user_id = (( SELECT auth.uid() AS uid))::text)))));


--
-- Name: calendar_occurrence_overrides calendar_occurrence_insert_via_plan; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY calendar_occurrence_insert_via_plan ON public.calendar_occurrence_overrides FOR INSERT TO authenticated WITH CHECK ((EXISTS ( SELECT 1
   FROM public.plans p
  WHERE ((p.id = calendar_occurrence_overrides.plan_id) AND (p.user_id = (( SELECT auth.uid() AS uid))::text)))));


--
-- Name: calendar_occurrence_overrides; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.calendar_occurrence_overrides ENABLE ROW LEVEL SECURITY;

--
-- Name: calendar_occurrence_overrides calendar_occurrence_select_via_plan; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY calendar_occurrence_select_via_plan ON public.calendar_occurrence_overrides FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.plans p
  WHERE ((p.id = calendar_occurrence_overrides.plan_id) AND (p.user_id = (( SELECT auth.uid() AS uid))::text)))));


--
-- Name: calendar_occurrence_overrides calendar_occurrence_update_via_plan; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY calendar_occurrence_update_via_plan ON public.calendar_occurrence_overrides FOR UPDATE TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.plans p
  WHERE ((p.id = calendar_occurrence_overrides.plan_id) AND (p.user_id = (( SELECT auth.uid() AS uid))::text))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM public.plans p
  WHERE ((p.id = calendar_occurrence_overrides.plan_id) AND (p.user_id = (( SELECT auth.uid() AS uid))::text)))));


--
-- Name: course_grades; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.course_grades ENABLE ROW LEVEL SECURITY;

--
-- Name: course_grades course_grades_delete_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY course_grades_delete_own ON public.course_grades FOR DELETE TO authenticated USING ((user_id = (auth.uid())::text));


--
-- Name: course_grades course_grades_insert_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY course_grades_insert_own ON public.course_grades FOR INSERT TO authenticated WITH CHECK ((user_id = (auth.uid())::text));


--
-- Name: course_grades course_grades_select_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY course_grades_select_own ON public.course_grades FOR SELECT TO authenticated USING ((user_id = (auth.uid())::text));


--
-- Name: course_grades course_grades_update_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY course_grades_update_own ON public.course_grades FOR UPDATE TO authenticated USING ((user_id = (auth.uid())::text)) WITH CHECK ((user_id = (auth.uid())::text));


--
-- Name: favourites; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.favourites ENABLE ROW LEVEL SECURITY;

--
-- Name: favourites favourites_delete_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY favourites_delete_own ON public.favourites FOR DELETE TO authenticated USING ((user_id = (auth.uid())::text));


--
-- Name: favourites favourites_insert_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY favourites_insert_own ON public.favourites FOR INSERT TO authenticated WITH CHECK ((user_id = (auth.uid())::text));


--
-- Name: favourites favourites_select_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY favourites_select_own ON public.favourites FOR SELECT TO authenticated USING ((user_id = (auth.uid())::text));


--
-- Name: favourites favourites_update_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY favourites_update_own ON public.favourites FOR UPDATE TO authenticated USING ((user_id = (auth.uid())::text)) WITH CHECK ((user_id = (auth.uid())::text));


--
-- Name: feedback; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.feedback ENABLE ROW LEVEL SECURITY;

--
-- Name: feedback feedback_delete_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY feedback_delete_own ON public.feedback FOR DELETE TO authenticated USING ((user_id = (auth.uid())::text));


--
-- Name: feedback feedback_insert_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY feedback_insert_own ON public.feedback FOR INSERT TO authenticated WITH CHECK ((user_id = (auth.uid())::text));


--
-- Name: feedback feedback_select_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY feedback_select_own ON public.feedback FOR SELECT TO authenticated USING ((user_id = (auth.uid())::text));


--
-- Name: feedback feedback_update_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY feedback_update_own ON public.feedback FOR UPDATE TO authenticated USING ((user_id = (auth.uid())::text)) WITH CHECK ((user_id = (auth.uid())::text));


--
-- Name: plan_instances; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.plan_instances ENABLE ROW LEVEL SECURITY;

--
-- Name: plan_instances plan_instances_delete_via_plan; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY plan_instances_delete_via_plan ON public.plan_instances FOR DELETE TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.plans p
  WHERE ((p.id = plan_instances.plan_id) AND (p.user_id = (auth.uid())::text)))));


--
-- Name: plan_instances plan_instances_insert_via_plan; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY plan_instances_insert_via_plan ON public.plan_instances FOR INSERT TO authenticated WITH CHECK ((EXISTS ( SELECT 1
   FROM public.plans p
  WHERE ((p.id = plan_instances.plan_id) AND (p.user_id = (auth.uid())::text)))));


--
-- Name: plan_instances plan_instances_select_via_plan; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY plan_instances_select_via_plan ON public.plan_instances FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.plans p
  WHERE ((p.id = plan_instances.plan_id) AND (p.user_id = (auth.uid())::text)))));


--
-- Name: plan_instances plan_instances_update_via_plan; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY plan_instances_update_via_plan ON public.plan_instances FOR UPDATE TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.plans p
  WHERE ((p.id = plan_instances.plan_id) AND (p.user_id = (auth.uid())::text))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM public.plans p
  WHERE ((p.id = plan_instances.plan_id) AND (p.user_id = (auth.uid())::text)))));


--
-- Name: plans; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.plans ENABLE ROW LEVEL SECURITY;

--
-- Name: plans plans_delete_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY plans_delete_own ON public.plans FOR DELETE TO authenticated USING ((user_id = (auth.uid())::text));


--
-- Name: plans plans_insert_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY plans_insert_own ON public.plans FOR INSERT TO authenticated WITH CHECK ((user_id = (auth.uid())::text));


--
-- Name: plans plans_select_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY plans_select_own ON public.plans FOR SELECT TO authenticated USING ((user_id = (auth.uid())::text));


--
-- Name: plans plans_update_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY plans_update_own ON public.plans FOR UPDATE TO authenticated USING ((user_id = (auth.uid())::text)) WITH CHECK ((user_id = (auth.uid())::text));


--
-- Name: session; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.session ENABLE ROW LEVEL SECURITY;

--
-- Name: session session_delete_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY session_delete_own ON public.session FOR DELETE TO authenticated USING ((user_id = (auth.uid())::text));


--
-- Name: session session_insert_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY session_insert_own ON public.session FOR INSERT TO authenticated WITH CHECK ((user_id = (auth.uid())::text));


--
-- Name: session session_select_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY session_select_own ON public.session FOR SELECT TO authenticated USING ((user_id = (auth.uid())::text));


--
-- Name: session session_update_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY session_update_own ON public.session FOR UPDATE TO authenticated USING ((user_id = (auth.uid())::text)) WITH CHECK ((user_id = (auth.uid())::text));


--
-- Name: user; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public."user" ENABLE ROW LEVEL SECURITY;

--
-- Name: user user_delete_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY user_delete_own ON public."user" FOR DELETE TO authenticated USING ((id = (auth.uid())::text));


--
-- Name: user user_insert_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY user_insert_own ON public."user" FOR INSERT TO authenticated WITH CHECK ((id = (auth.uid())::text));


--
-- Name: user user_select_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY user_select_own ON public."user" FOR SELECT TO authenticated USING ((id = (auth.uid())::text));


--
-- Name: user user_update_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY user_update_own ON public."user" FOR UPDATE TO authenticated USING ((id = (auth.uid())::text)) WITH CHECK ((id = (auth.uid())::text));


--
-- Name: verification; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.verification ENABLE ROW LEVEL SECURITY;

--
-- Name: verification verification_deny_all; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY verification_deny_all ON public.verification TO authenticated USING (false) WITH CHECK (false);


--
-- PostgreSQL database dump complete
--
