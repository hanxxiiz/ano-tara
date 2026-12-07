import 'package:flutter/material.dart';

import '../../../../components/organisms/app_top_bar.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../components/molecules/app_empty_state.dart';
import 'package:iconsax/iconsax.dart';

class SubscriptionScreen extends StatelessWidget {
  const SubscriptionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: const AppTopBar(title: 'Manage Subscription'),
      body: const Center(
        child: AppEmptyState(
          icon: Iconsax.wallet_25,
          title: 'No subscription details',
          message: 'Subscription information is not available.',
        ),
      ),
    );
  }
}
