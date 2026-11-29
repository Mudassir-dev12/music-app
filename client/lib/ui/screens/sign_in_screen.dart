import 'package:flutter/material.dart';

class SignInScreen extends StatelessWidget {
  const SignInScreen({super.key, this.nextLocation});
  final String? nextLocation;

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: Text('Sign In')));
  }
}
