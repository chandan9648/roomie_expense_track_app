/// Registers the app-wide controllers with GetX. Both live for the whole
/// session (they own the Firebase auth and Firestore listeners), so they are
/// permanent: no route change can delete them and drop the live data.
library;

import 'package:get/get.dart';

import 'auth_controller.dart';
import 'household_controller.dart';

class AppBinding extends Bindings {
  @override
  void dependencies() {
    // Firebase must already be initialised; main() only installs this
    // binding once it is.
    final auth = Get.put(AuthController(), permanent: true);
    final household = Get.put(HouseholdController(), permanent: true);
    // The household listeners follow whoever is signed in. setUser ignores
    // repeats, so the many unrelated auth updates cost nothing.
    auth.addListener(() => household.setUser(auth.user));
  }
}
