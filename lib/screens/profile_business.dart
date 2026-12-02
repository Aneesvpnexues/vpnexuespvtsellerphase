import 'package:flutter/material.dart';

import 'profile_screen.dart';

/// Entry point for the Business tab of the profile (Zeplin
/// "Android Compact - 152"). The tabbar and sliding section live in
/// [ProfileScreen], so this screen simply opens that page on tab 1.
class ProfileBusinessScreen extends StatelessWidget {
  const ProfileBusinessScreen({super.key});

  @override
  Widget build(BuildContext context) => const ProfileScreen(initialTab: 1);
}
