/* Internal test-only seams for `pkg/ui_desktop/mac/desktop_mac_tests.m`.
 * Compiled only when `-DBLOODY_UI_DESKTOP_TESTING` is defined; not part of `desktop_abi.h`.
 */
#ifndef BLOODY_UI_DESKTOP_MAC_TEST_HOOKS_H
#define BLOODY_UI_DESKTOP_MAC_TEST_HOOKS_H

#ifdef BLOODY_UI_DESKTOP_TESTING

#import <Foundation/Foundation.h>
#include <stdint.h>

/* Overrides `[UNUserNotificationCenter currentNotificationCenter]` (including `nil`). */
void bloody_ui_desktop_test_set_notification_center(id _Nullable center);
/* -1 = use real `[NSBundle mainBundle]` check, 0 = false, 1 = true. */
void bloody_ui_desktop_test_set_has_bundle(int state);
/* -1 = use real `NSApp != nil` check, 0 = false, 1 = true. */
void bloody_ui_desktop_test_set_has_app(int state);
/* -1 = use production default timeout; >= 0 = bounded wait in nanoseconds. */
void bloody_ui_desktop_test_set_delegate_install_timeout_ns(int64_t timeout_ns);
/* Number of main-queue delegate-install blocks dispatched since the last reset. */
uint64_t bloody_ui_desktop_test_delegate_install_dispatches(void);
/* Overrides `[NSPasteboard generalPasteboard]` (including `nil`). */
void bloody_ui_desktop_test_set_pasteboard(id _Nullable pasteboard);
/* Overrides `[[NSWorkspace sharedWorkspace] openURL:]`; pass NULL to restore the real opener. */
void bloody_ui_desktop_test_set_url_opener(BOOL (^ _Nullable opener)(NSURL * _Nonnull url));
/* Overrides `[[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:]`; pass NULL to restore the real revealer. */
void bloody_ui_desktop_test_set_file_revealer(void (^ _Nullable revealer)(NSURL * _Nonnull url));
/* Resets notification auth state, delegate, click queue, result slots, and test hooks.
 * Must be called on the main thread when no other thread is calling into `desktop_mac.m`.
 */
void bloody_ui_desktop_test_reset(void);

#endif /* BLOODY_UI_DESKTOP_TESTING */

#endif /* BLOODY_UI_DESKTOP_MAC_TEST_HOOKS_H */
