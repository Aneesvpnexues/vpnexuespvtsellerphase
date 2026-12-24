import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/product_store.dart';
import 'package:seller_app/services/app_environment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // Reset product store
    ProductStore.instance.clear();
    AppEnvironment.debugForceTestAuthBypass = false;
    AppEnvironment.debugForceTestOrderReads = false;
  });

  tearDown(() {
    AppEnvironment.debugForceTestAuthBypass = false;
    AppEnvironment.debugForceTestOrderReads = false;
  });

  test('Production configuration never seeds demo products', () async {
    // Production-like: no test auth bypass / no test order reads.
    AppEnvironment.debugForceTestAuthBypass = false;
    AppEnvironment.debugForceTestOrderReads = false;

    await seedDemoProducts();

    expect(ProductStore.instance.count, 0,
        reason: 'Demo products should not be seeded in production');
  });

  test('Permitted development configuration can use demo fixtures', () async {
    // Dev-like: test auth bypass + test order reads enabled.
    AppEnvironment.debugForceTestAuthBypass = true;
    AppEnvironment.debugForceTestOrderReads = true;

    // Explicitly call the function since it's no longer called automatically
    await seedDemoProducts();

    expect(ProductStore.instance.count, greaterThan(0),
        reason: 'Demo products should be seeded in dev mode');
  });
}
