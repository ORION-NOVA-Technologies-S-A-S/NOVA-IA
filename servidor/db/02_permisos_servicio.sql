-- Permisos del servicio "funciones" (service_role) sobre las tablas compartidas.
-- En Supabase service_role tenía acceso total; aquí damos solo lo que usa el servicio.
\set ON_ERROR_STOP on
grant select on public.admins to service_role;
grant select, insert, update on public.docs to service_role;
grant execute on function public.doc_set(text, jsonb), public.doc_merge(text, jsonb) to service_role;
notify pgrst, 'reload schema';
