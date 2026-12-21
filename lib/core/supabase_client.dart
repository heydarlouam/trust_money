/// Backwards-compatible import for the existing user data layer.
/// The object exported as [supabase] is a Runflare HTTP client; it performs
/// no Supabase SDK, PostgREST, or Supabase Auth requests.
export 'runflare_client.dart'
    show supabase, RunflareClient, AuthState, AuthChangeEvent, Session,
        RunflareUser, PostgresChangeEvent, PostgresChangeFilter,
        PostgresChangeFilterType, PostgresChangePayload, RealtimeChannel,
        AuthException, PostgrestException, UserAttributes;
