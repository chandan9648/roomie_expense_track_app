import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../state/notification_controller.dart';

void showNotificationSettings(BuildContext context) {
  showDialog<void>(
    context: context,
    builder: (context) => GetBuilder<NotificationController>(
      builder: (state) => AlertDialog(
        title: const Text('Flat notifications'),
        content: Text(state.busy
            ? 'Connecting notifications…'
            : state.error.isNotEmpty
                ? state.error
                : state.enabled
                    ? 'Notifications are on. Changes made by your roommates will appear here, even when the app is closed.'
                    : 'Allow notifications to get expense and flat updates from your roommates. Enable Flat updates and popups in your phone notification settings.'),
        actions: [
          TextButton(
              onPressed: state.busy ? null : state.syncToken,
              child: const Text('Retry')),
          TextButton(
              onPressed: state.openSettings,
              child: const Text('Phone settings')),
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done')),
        ],
      ),
    ),
  );
}
