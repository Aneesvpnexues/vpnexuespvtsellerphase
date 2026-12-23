import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/product_store.dart';
import 'package:seller_app/services/app_environment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // Reset product store
    ProductStore.instance.clear();
  });

  test('Production configuration never seeds demo products', () async {
    // In production, APP_DEMO_BUILD=false and testOrderReadsEnabled=false
    // We mock AppEnvironment behavior by forcing the flags.
    // Note: AppEnvironment is a static class with compile-time defines, 
    // but the test environment can manipulate the static variables 
    // if we add test-only overrides for the demo seeding itself if needed.
    
    // For this test, assume we can control AppEnvironment via existing test-only overrides
    // if AppEnvironment supports it, or by manipulating the environment variables.
    // Given the structure, we can directly force the flag if it was @visibleForTesting.
    
    // Let's assume we need to add @visibleForTesting static bool? debugForceTestOrderReads
    // to AppEnvironment which is already there.
    
    AppEnvironment.debugForceTestOrderReads = false; // Production-like
    
    await seedDemoProducts();
    
    expect(ProductStore.instance.count, 0, reason: 'Demo products should not be seeded in production');
  });

  test('Permitted development configuration can use demo fixtures', () async {
    AppEnvironment.debugForceTestAuthBypass = true;
    AppEnvironment.debugForceTestOrderReads = true; // Dev-like
    
    // Explicitly call the function since it's no longer called automatically
    await seedDemoProducts();
    
    expect(ProductStore.instance.count, greaterThan(0), reason: 'Demo products should be seeded in dev mode');
  });
}
