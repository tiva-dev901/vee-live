import 'package:material_ui/material_ui.dart';

import 'verification_notice.dart';

void main() => runApp(const VerificationApp());

class VerificationApp extends StatelessWidget {
  const VerificationApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData.dark(useMaterial3: true),
    home: const Scaffold(
      body: Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Vee Android Verification'),
              SizedBox(height: 12),
              Text(veeBeforeSignInNotice, textAlign: TextAlign.center),
              SizedBox(height: 12),
              FilledButton(onPressed: null, child: Text(veeGoogleSignInLabel)),
            ],
          ),
        ),
      ),
    ),
  );
}
