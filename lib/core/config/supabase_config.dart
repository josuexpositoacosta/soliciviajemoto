/// Conexión con el backend (Supabase) y con Google.
///
/// Lo de aquí es **público por diseño**: la URL y la clave anónima viajan dentro de cualquier app de
/// Supabase y la seguridad la dan las políticas RLS de la base de datos (supabase/migrations). El ID del
/// cliente web de Google tampoco es secreto. Lo que NUNCA va aquí: la clave `service_role`, la contraseña
/// de la base de datos ni el secreto del cliente de Google.
abstract final class SupabaseConfig {
  /// Proyecto `soliciviajemoto-dev` (supabase/README.md).
  static const String url = 'https://xidjnqwjzawclqqjkvtf.supabase.co';

  /// Clave anónima (rol `anon`).
  static const String anonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSI'
      'sInJlZiI6InhpZGpucXdqemF3Y2xxcWprdnRmIiwicm9sZSI6ImFub24iLCJ'
      'pYXQiOjE3OTc4NzU1OTcsImV4cCI6MjExMzQ1MTU5N30.87HOgyzOkJtKRpn'
      'B6Ncd0gJd0IkCZuVZW1sCQRmEZbo';

  /// ID del cliente OAuth **web** de Google («Supabase web», docs/07-decisiones.md).
  /// En Android se pasa como `serverClientId`: el token que devuelve Google va dirigido a este cliente,
  /// que es el que Supabase tiene configurado.
  static const String googleWebClientId =
      '360970462750-37pdsikugdp0tbklop97fnbtrejl8f0e.apps.googleusercontent.com';
}
