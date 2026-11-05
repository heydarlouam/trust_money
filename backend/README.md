# بک‌اند Trust Money (Supabase)

این فولدر شامل سرویس‌های بک‌اند پروژه با Supabase است.

## ساختار پوشه‌ها

```
backend/
├── supabase_config.dart        # تنظیمات اولیه سوپابیس (URL و Anon Key)
└── services/
    └── auth_service.dart       # سرویس احراز هویت (ثبت نام، ورود، خروج)
```

---

## راه‌اندازی سوپابیس

### ۱. ساخت پروژه در Supabase

1. به [supabase.com](https://supabase.com) بروید و ثبت نام کنید.
2. یک پروژه جدید بسازید.
3. بعد از ساخته شدن، به **Settings ← API** بروید.
4. `Project URL` و `anon public` key را کپی کنید.

### ۲. قرار دادن کلیدها در پروژه

فایل `backend/supabase_config.dart` را باز کنید و مقادیر زیر را جایگزین کنید:

```dart
static const String supabaseUrl = 'https://your-project.supabase.co';
static const String supabaseAnonKey = 'your-anon-public-key';
```

### ۳. ساخت جدول profiles (اختیاری اما توصیه شده)

در SQL Editor سوپابیس این دستور را اجرا کنید:

```sql
-- جدول پروفایل کاربران
create table if not exists public.profiles (
  id uuid references auth.users on delete cascade primary key,
  full_name text,
  phone text,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

-- فعال کردن RLS
alter table public.profiles enable row level security;

-- پالیسی: هر کاربر فقط می‌تواند پروفایل خودش را ببیند
create policy "Users can view own profile"
  on public.profiles for select
  using (auth.uid() = id);

-- پالیسی: هر کاربر فقط می‌تواند پروفایل خودش را آپدیت کند
create policy "Users can update own profile"
  on public.profiles for update
  using (auth.uid() = id);

-- تریگر: بعد از ساخت یوزر جدید، پروفایل هم ساخته شود
create or replace function public.handle_new_user()
returns trigger as $$
begin
  insert into public.profiles (id, full_name)
  values (new.id, new.raw_user_meta_data->>'full_name');
  return new;
end;
$$ language plpgsql security definer;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();
```

### ۴. فعال کردن تأیید ایمیل

1. در Supabase به **Authentication ← Providers** بروید.
2. ایمیل (Email) را فعال کنید.
3. گزینه **Confirm email** را فعال کنید (به صورت پیش‌فرض فعال است).

### ۵. تنظیم Redirect URLs (برای Flutter Web)

در **Authentication ← URL Configuration**:

- `Redirect URLs` را اضافه کنید:
  - برای توسعه محلی: `http://localhost:3000`
  - برای پروداکشن: دامنه خودتان

---

## نکات

- این وب اپلیکیشن فقط برای **کاربران** است (نه ادمین).
- بعد از ثبت نام، ایمیل تأیید ارسال می‌شود و کاربر فقط بعد از تأیید ایمیل می‌تواند وارد شود.
