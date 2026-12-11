import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';

class DetailedItemViewScreen extends StatelessWidget {
  const DetailedItemViewScreen({super.key, required this.itemName, required this.itemDetails, required this.price});

  final String itemName;
  final String itemDetails;
  final String price;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.homeBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: AppColors.darkGreenInk),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(itemName, style: AppTextStyles.homeSection),
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: 200,
              width: double.infinity,
              decoration: BoxDecoration(
                color: AppColors.limeLight.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Center(
                child: Icon(Icons.inventory_2, size: 80, color: AppColors.darkCard),
              ),
            ),
            const SizedBox(height: 20),
            Text(itemName, style: AppTextStyles.homeHeroBig.copyWith(color: AppColors.darkGreenInk)),
            const SizedBox(height: 8),
            Text(price, style: AppTextStyles.homeHeroSmall.copyWith(color: AppColors.primary)),
            const SizedBox(height: 16),
            Text(itemDetails, style: AppTextStyles.homeHeroDesc.copyWith(color: AppColors.textSecondary)),
            const Spacer(),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      side: const BorderSide(color: AppColors.darkCard),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Text('Back', style: TextStyle(color: AppColors.darkCard, fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Action executed successfully!')),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.darkCard,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Text('Perform Action', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
