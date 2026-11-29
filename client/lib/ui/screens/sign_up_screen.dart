import 'package:flutter/material.dart';

class SignUpScreen extends StatelessWidget {
  const SignUpScreen({super.key, this.nextLocation});
  final String? nextLocation;

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: Text('Sign Up')));
  }
}
