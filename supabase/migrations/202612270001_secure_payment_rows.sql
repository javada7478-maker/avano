-- Secure, row-scoped access to payment metadata.
-- Public callers receive approved ads with internal/payment fields filtered out.
CREATE OR REPLACE FUNCTION public.avano_secure_rows(
  p_kind text,
  p_scope text DEFAULT 'own',
  p_status text DEFAULT NULL,
  p_category_id uuid DEFAULT NULL,
  p_search text DEFAULT NULL,
  p_sort text DEFAULT 'newest',
  p_limit integer DEFAULT 80,
  p_offset integer DEFAULT 0,
  p_ids uuid[] DEFAULT NULL
)
RETURNS SETOF jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_admin boolean := COALESCE(public.is_avano_admin(), false);
  v_limit integer := LEAST(GREATEST(COALESCE(p_limit,80),1),2000);
  v_offset integer := GREATEST(COALESCE(p_offset,0),0);
BEGIN
  IF p_kind NOT IN ('ads','promotions') OR p_scope NOT IN ('public','own','admin') THEN
    RAISE EXCEPTION 'درخواست نامعتبر است';
  END IF;
  IF p_scope='admin' AND NOT v_admin THEN
    RAISE EXCEPTION 'دسترسی مدیر لازم است';
  END IF;
  IF p_scope='own' AND v_uid IS NULL THEN
    RAISE EXCEPTION 'ورود لازم است';
  END IF;
  IF p_scope='public' AND p_kind<>'ads' THEN
    RAISE EXCEPTION 'درخواست نامعتبر است';
  END IF;

  IF p_kind='ads' THEN
    RETURN QUERY
    SELECT CASE WHEN p_scope='public'
      THEN (
        SELECT COALESCE(jsonb_object_agg(e.key,e.value),'{}'::jsonb)
        FROM jsonb_each(to_jsonb(a)) AS e(key,value)
        WHERE e.key !~* '(payment|receipt|transaction|internal|admin|moderation)'
      ) || jsonb_build_object('avano_categories',
           CASE WHEN c.name IS NULL THEN NULL ELSE jsonb_build_object('name',c.name) END)
      ELSE to_jsonb(a) || jsonb_build_object('avano_categories',
           CASE WHEN c.name IS NULL THEN NULL ELSE jsonb_build_object('name',c.name) END)
      END
    FROM public.avano_ads a
    LEFT JOIN public.avano_categories c ON c.id=a.category_id
    WHERE
      ((p_scope='public' AND a.status='approved')
       OR (p_scope='own' AND a.user_id=v_uid)
       OR (p_scope='admin' AND v_admin))
      AND (p_status IS NULL OR a.status=p_status)
      AND (p_category_id IS NULL OR a.category_id=p_category_id)
      AND (p_ids IS NULL OR a.id=ANY(p_ids))
      AND (p_search IS NULL OR p_search='' OR
           a.title ILIKE '%'||p_search||'%' OR
           a.description ILIKE '%'||p_search||'%' OR
           a.city ILIKE '%'||p_search||'%')
    ORDER BY
      CASE WHEN p_sort='cheap' THEN a.price END ASC NULLS LAST,
      CASE WHEN p_sort='expensive' THEN a.price END DESC NULLS LAST,
      a.created_at DESC
    LIMIT v_limit OFFSET v_offset;
  ELSE
    IF p_scope='public' THEN RAISE EXCEPTION 'دسترسی مجاز نیست'; END IF;
    RETURN QUERY
    SELECT to_jsonb(p)
    FROM public.avano_promotions p
    WHERE
      ((p_scope='own' AND p.user_id=v_uid)
       OR (p_scope='admin' AND v_admin))
      AND (p_status IS NULL OR
           (p_status='active' AND p.status IN ('active','paused')) OR
           (p_status<>'active' AND p.status=p_status))
      AND (p_ids IS NULL OR p.id=ANY(p_ids))
    ORDER BY p.created_at DESC
    LIMIT v_limit OFFSET v_offset;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.avano_secure_rows(text,text,text,uuid,text,text,integer,integer,uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.avano_secure_rows(text,text,text,uuid,text,text,integer,integer,uuid[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.avano_secure_rows(text,text,text,uuid,text,text,integer,integer,uuid[]) TO anon;
