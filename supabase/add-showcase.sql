-- 발표용 공개 링크(익명 사본) 추가. 이미 schema.sql 을 실행한 Supabase 프로젝트에 이 파일만 한 번 실행한다.
-- 여러 번 실행해도 안전하다. ud_ 로 시작하는 것만 만들고 다른 앱은 건드리지 않는다.
-- ───────────── 발표용 공개본(익명 사본) ─────────────
-- 교사가 PIN 으로 만들고·끄고, 누구나 추측하기 어려운 토큰으로 읽기만 한다(로그인 없이 질문 수사판·상영 보기).
-- 사본은 교사 화면이 별명을 「1모둠 탐정 A」처럼 바꿔 만든 것이고, 학급 코드·PIN·기기 id 는 들어가지 않는다.
create table if not exists public.ud_showcases (
  token      text primary key,
  class_code text not null unique references public.ud_classes(code) on delete cascade,
  data       jsonb not null,
  updated_at timestamptz not null default now()
);
alter table public.ud_showcases enable row level security;
revoke all on public.ud_showcases from anon, authenticated;

create or replace function public.ud_showcase_status(p_code text, p_pin text)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare v_code text := upper(p_code); v_token text; v_at timestamptz;
begin
  if not exists (select 1 from ud_classes where code = v_code and teacher_pin_hash = crypt(p_pin, teacher_pin_hash)) then
    return jsonb_build_object('ok', false);
  end if;
  select token, updated_at into v_token, v_at from ud_showcases where class_code = v_code;
  return jsonb_build_object('ok', true, 'token', v_token, 'at', v_at);
end $$;

create or replace function public.ud_publish_showcase(p_code text, p_pin text, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_code text := upper(p_code); v_token text; v_at timestamptz := now();
begin
  if not exists (select 1 from ud_classes where code = v_code and teacher_pin_hash = crypt(p_pin, teacher_pin_hash)) then
    return jsonb_build_object('ok', false, 'error', 'pin');
  end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' or octet_length(p_data::text) > 1000000 then
    return jsonb_build_object('ok', false, 'error', 'data');
  end if;
  update ud_showcases set data = p_data, updated_at = v_at where class_code = v_code returning token into v_token;
  if v_token is null then
    v_token := translate(encode(gen_random_bytes(18), 'base64'), '+/=', '-_');  -- 24자, 주소에 그대로 쓸 수 있는 글자만
    insert into ud_showcases (token, class_code, data, updated_at) values (v_token, v_code, p_data, v_at);
  end if;
  return jsonb_build_object('ok', true, 'token', v_token, 'at', v_at);
end $$;

create or replace function public.ud_unpublish_showcase(p_code text, p_pin text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_code text := upper(p_code);
begin
  if not exists (select 1 from ud_classes where code = v_code and teacher_pin_hash = crypt(p_pin, teacher_pin_hash)) then
    return jsonb_build_object('ok', false);
  end if;
  delete from ud_showcases where class_code = v_code;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.ud_get_showcase(p_token text)
returns jsonb language sql stable security definer set search_path = public, extensions as $$
  select coalesce(
    (select jsonb_build_object('ok', true, 'data', data, 'at', updated_at) from ud_showcases where token = p_token),
    jsonb_build_object('ok', false));
$$;

grant execute on function
  public.ud_showcase_status(text, text),
  public.ud_publish_showcase(text, text, jsonb),
  public.ud_unpublish_showcase(text, text),
  public.ud_get_showcase(text)
to anon, authenticated;
