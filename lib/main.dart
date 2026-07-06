import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
// 1. Import Provider
import 'package:project_uas/providers/theme_provider.dart'; 
// 2. Import SplashScreen (atau file awalmu)
import 'package:project_uas/screens/splash_screen.dart'; 

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: 'https://vxyrdtzgvobbsazvsltx.supabase.co',
    publishableKey: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InZ4eXJkdHpndm9iYnNhenZzbHR4Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODA2NjIwMTEsImV4cCI6MjA5NjIzODAxMX0.lGxfB6jDDRIdr_DQTtuiDLF2CzSyBZmINvDw8cO3vg8',
  );

  runApp(const ProviderScope(child: MyApp()));
}

class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Memantau perubahan tema dari Provider
    final themeMode = ref.watch(themeProvider);
    
    return MaterialApp(
      debugShowCheckedModeBanner: false, // Biar tampilan rapi
      themeMode: themeMode,
      theme: ThemeData.light(),
      darkTheme: ThemeData.dark(),
      // Gunakan SplashScreen agar alur login-mu tidak berantakan
      home: const SplashScreen(), 
    );
  }
}