import 'package:sixam_mart/features/voyage/voyage_screens.dart';
import 'package:sixam_mart/features/auth/pin_auth.dart';
import 'package:demandium/feature/auth/controller/auth_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sixam_mart/features/cart/controllers/cart_controller.dart';
import 'package:sixam_mart/features/favourite/controllers/favourite_controller.dart';
import 'package:sixam_mart/features/home/controllers/home_controller.dart';
import 'package:sixam_mart/features/profile/widgets/notification_status_change_bottom_sheet.dart';
import 'package:sixam_mart/features/rental_module/rental_cart_screen/controllers/taxi_cart_controller.dart';
import 'package:sixam_mart/features/splash/controllers/splash_controller.dart';
import 'package:sixam_mart/common/controllers/theme_controller.dart';
import 'package:sixam_mart/features/profile/controllers/profile_controller.dart';
import 'package:sixam_mart/features/auth/controllers/auth_controller.dart';
import 'package:sixam_mart/helper/auth_helper.dart';
import 'package:sixam_mart/helper/date_converter.dart';
import 'package:sixam_mart/helper/price_converter.dart';
import 'package:sixam_mart/helper/responsive_helper.dart';
import 'package:sixam_mart/helper/route_helper.dart';
import 'package:sixam_mart/util/app_constants.dart';
import 'package:sixam_mart/util/dimensions.dart';
import 'package:sixam_mart/util/images.dart';
import 'package:sixam_mart/util/styles.dart';
import 'package:sixam_mart/common/widgets/confirmation_dialog.dart';
import 'package:sixam_mart/common/widgets/custom_image.dart';
import 'package:sixam_mart/common/widgets/footer_view.dart';
import 'package:sixam_mart/common/widgets/menu_drawer.dart';
import 'package:sixam_mart/common/widgets/web_menu_bar.dart';
import 'package:sixam_mart/features/profile/widgets/profile_button_widget.dart';
import 'package:sixam_mart/features/profile/widgets/profile_card_widget.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:sixam_mart/features/profile/widgets/web_profile_widget.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  @override
  void initState() {
    super.initState();

    if (AuthHelper.isLoggedIn() &&
        Get.find<ProfileController>().userInfoModel == null) {
      Get.find<ProfileController>().getUserInfo();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool showWalletCard =
        Get.find<SplashController>().configModel!.customerWalletStatus == 1 ||
            Get.find<SplashController>().configModel!.loyaltyPointStatus == 1;
    bool isLoggedIn = AuthHelper.isLoggedIn();
    bool isDesktop = ResponsiveHelper.isDesktop(context);

    return Scaffold(
      appBar: isDesktop ? const WebMenuBar() : null,
      endDrawer: const MenuDrawer(),
      endDrawerEnableOpenDragGesture: false,
      key: UniqueKey(),
      body: GetBuilder<ProfileController>(builder: (profileController) {
        bool isLoading = isLoggedIn && profileController.userInfoModel == null;
        return isDesktop
            ? (isLoading
                ? const Center(child: CircularProgressIndicator())
                : SingleChildScrollView(
                    child: FooterView(
                      minHeight: isLoggedIn ? 0.6 : 0.35,
                      child: const WebProfileWidget(),
                    ),
                  ))
            : Stack(clipBehavior: Clip.none, children: [
                Container(
                  width: 1170,
                  height: double.infinity,
                  color: Theme.of(context).primaryColor,
                ),
                SizedBox(
                  width: context.width,
                  height: 240,
                  child: Center(
                      child: Image.asset(Images.profileBg,
                          height: 240, width: 1170, fit: BoxFit.fill)),
                ),
                Positioned(
                  top: MediaQuery.of(context).padding.top + 10,
                  left: 0,
                  right: 0,
                  child: Text(
                    'profile'.tr,
                    textAlign: TextAlign.center,
                    style: robotoMedium.copyWith(
                        fontSize: Dimensions.fontSizeLarge,
                        fontWeight: FontWeight.w600,
                        color: Colors.white),
                  ),
                ),
                Positioned(
                  top: MediaQuery.of(context).padding.top,
                  left: 10,
                  child: IconButton(
                    icon: const Icon(Icons.arrow_back_ios,
                        color: Colors.white, size: 20),
                    onPressed: () => Get.back(),
                  ),
                ),
                if (isLoading)
                  const Center(child: CircularProgressIndicator(color: Colors.white))
                else ...[
                  Positioned(
                    top: MediaQuery.of(context).padding.top + 55,
                    left: 0,
                    right: 0,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: Dimensions.paddingSizeExtremeLarge),
                      child: Row(children: [
                        ClipOval(
                            child: CustomImage(
                          placeholder: Images.guestIcon,
                          image:
                              '${(profileController.userInfoModel != null && isLoggedIn) ? profileController.userInfoModel!.imageFullUrl : ''}',
                          height: 70,
                          width: 70,
                          fit: BoxFit.cover,
                          color: isLoggedIn &&
                                  profileController
                                          .userInfoModel?.imageFullUrl !=
                                      null
                              ? null
                              : Colors.white,
                        )),
                        const SizedBox(width: Dimensions.paddingSizeDefault),
                        Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isLoggedIn
                                      ? '${profileController.userInfoModel?.fName ?? ''} ${profileController.userInfoModel?.lName ?? ''}'
                                      : 'guest_user'.tr,
                                  style: robotoBold.copyWith(
                                      fontSize: Dimensions.fontSizeExtraLarge,
                                      color: Colors.white),
                                ),
                                const SizedBox(
                                    height: Dimensions.paddingSizeExtraSmall),
                                isLoggedIn
                                    ? Text(
                                        '${'joined'.tr} ${DateConverter.containTAndZToUTCFormat(profileController.userInfoModel!.createdAt!)}',
                                        style: robotoMedium.copyWith(
                                            fontSize:
                                                Dimensions.fontSizeSmall,
                                            color: Colors.white
                                                .withValues(alpha: 0.7)),
                                      )
                                    : InkWell(
                                        onTap: () async {
                                          await Get.toNamed(
                                              RouteHelper.getSignInRoute(
                                                  Get.currentRoute));
                                          if (AuthHelper.isLoggedIn()) {
                                            profileController.getUserInfo();
                                          }
                                        },
                                        child: Text(
                                          'login_to_view_all_feature'.tr,
                                          style: robotoMedium.copyWith(
                                              fontSize:
                                                  Dimensions.fontSizeSmall,
                                              color: Colors.white
                                                  .withValues(alpha: 0.7)),
                                        ),
                                      ),
                              ]),
                        ),
                        const SizedBox(width: Dimensions.paddingSizeDefault),
                        isLoggedIn
                            ? InkWell(
                                onTap: () => Get.toNamed(
                                    RouteHelper.getUpdateProfileRoute()),
                                child: Container(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Theme.of(context).cardColor,
                                    boxShadow: [
                                      BoxShadow(
                                          color: Theme.of(context)
                                              .primaryColor
                                              .withValues(alpha: 0.05),
                                          blurRadius: 5,
                                          spreadRadius: 1,
                                          offset: const Offset(3, 3))
                                    ],
                                  ),
                                  padding: const EdgeInsets.all(
                                      Dimensions.paddingSizeSmall),
                                  child: const Icon(Icons.edit_outlined,
                                      size: 16, color: const Color(0xFF0E4D3A)),
                                ),
                              )
                            : InkWell(
                                onTap: () async {
                                  await Get.toNamed(
                                      RouteHelper.getSignInRoute(
                                          Get.currentRoute));
                                  if (AuthHelper.isLoggedIn()) {
                                    profileController.getUserInfo();
                                  }
                                },
                                child: Container(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(
                                        Dimensions.radiusDefault),
                                    color: Theme.of(context).primaryColor,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                      vertical: Dimensions.paddingSizeSmall,
                                      horizontal:
                                          Dimensions.paddingSizeLarge),
                                  child: Text(
                                    'login'.tr,
                                    style: robotoMedium.copyWith(
                                        color: Colors.white),
                                  ),
                                ),
                              ),
                      ]),
                    ),
                  ),
                  Positioned(
                    top: 180,
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      width: double.infinity,
                      padding:
                          const EdgeInsets.all(Dimensions.paddingSizeLarge),
                      decoration: BoxDecoration(
                        borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(30)),
                        color: Theme.of(context).cardColor,
                      ),
                      child: SingleChildScrollView(
                        child: Column(children: [
                          (showWalletCard && isLoggedIn)
                              ? Row(children: [
                                  Get.find<SplashController>()
                                              .configModel!
                                              .loyaltyPointStatus ==
                                          1
                                      ? Expanded(
                                          child: ProfileCardWidget(
                                          image: Images.loyaltyIcon,
                                          data: profileController
                                                      .userInfoModel!
                                                      .loyaltyPoint !=
                                                  null
                                              ? profileController
                                                  .userInfoModel!.loyaltyPoint
                                                  .toString()
                                              : '0',
                                          title: 'loyalty_points'.tr,
                                        ))
                                      : const SizedBox(),
                                  SizedBox(
                                      width: Get.find<SplashController>()
                                                  .configModel!
                                                  .loyaltyPointStatus ==
                                              1
                                          ? Dimensions.paddingSizeSmall
                                          : 0),
                                  isLoggedIn
                                      ? Expanded(
                                          child: ProfileCardWidget(
                                          image: Images.shoppingBagIcon,
                                          data: profileController
                                              .userInfoModel!.orderCount
                                              .toString(),
                                          title: 'total_order'.tr,
                                        ))
                                      : const SizedBox(),
                                  SizedBox(
                                      width: Get.find<SplashController>()
                                                  .configModel!
                                                  .customerWalletStatus ==
                                              1
                                          ? Dimensions.paddingSizeSmall
                                          : 0),
                                  Get.find<SplashController>()
                                              .configModel!
                                              .customerWalletStatus ==
                                          1
                                      ? Expanded(
                                          child: ProfileCardWidget(
                                          image: Images.walletProfile,
                                          data: PriceConverter.convertPrice(
                                              profileController.userInfoModel!
                                                  .walletBalance),
                                          title: 'wallet_balance'.tr,
                                        ))
                                      : const SizedBox(),
                                ])
                              : const SizedBox(),
                          const SizedBox(
                              height: Dimensions.paddingSizeDefault),
                          ProfileButtonWidget(
                              icon: Icons.tonality_outlined,
                              title: 'dark_mode'.tr,
                              isButtonActive: Get.isDarkMode,
                              onTap: () {
                                Get.find<ThemeController>().toggleTheme();
                              }),
                          const SizedBox(height: Dimensions.paddingSizeSmall),
                          isLoggedIn
                              ? GetBuilder<AuthController>(
                                  builder: (authController) {
                                  return ProfileButtonWidget(
                                    icon: Icons.notifications,
                                    title: 'notification'.tr,
                                    isButtonActive:
                                        authController.notification,
                                    onTap: () {
                                      Get.bottomSheet(
                                          const NotificationStatusChangeBottomSheet());
                                    },
                                  );
                                })
                              : const SizedBox(),
                          SizedBox(
                              height: isLoggedIn
                                  ? Dimensions.paddingSizeSmall
                                  : 0),
                          // Je Voyage: the history of the customer's trips.
                          if (isLoggedIn) ...[
                            ProfileButtonWidget(
                              icon: Icons.history,
                              title: 'Mes voyages passés',
                              onTap: () => Get.to(() => const VoyageBookingsScreen(history: true)),
                            ),
                            const SizedBox(height: Dimensions.paddingSizeSmall),
                          ],
                          // Noor: sign-in PIN (number + 4 digits, no SMS).
                          if (isLoggedIn) ...[
                            ProfileButtonWidget(
                              icon: Icons.pin_outlined,
                              title: 'Code PIN de connexion',
                              onTap: () async {
                                final has = await PinAuth.hasPin();
                                showPinSheet(change: has == true);
                              },
                            ),
                            const SizedBox(height: Dimensions.paddingSizeSmall),
                          ],
                          isLoggedIn &&
                                  Get.find<SplashController>()
                                      .configModel!
                                      .centralizeLoginSetup!
                                      .manualLoginStatus!
                              ? ProfileButtonWidget(
                                  icon: Icons.lock,
                                  title: 'change_password'.tr,
                                  onTap: () {
                                    Get.toNamed(
                                        RouteHelper.getResetPasswordRoute(
                                            phone: '',
                                            email: '',
                                            token: '',
                                            page: 'password-change'));
                                  })
                              : const SizedBox(),
                          SizedBox(
                              height: isLoggedIn &&
                                      Get.find<SplashController>()
                                          .configModel!
                                          .centralizeLoginSetup!
                                          .manualLoginStatus!
                                  ? Dimensions.paddingSizeSmall
                                  : 0),
                          isLoggedIn
                              ? ProfileButtonWidget(
                                  icon: Icons.delete,
                                  title: 'delete_account'.tr,
                                  iconImage: Images.profileDelete,
                                  color: Theme.of(context).colorScheme.error,
                                  onTap: () {
                                    Get.dialog(
                                        ConfirmationDialog(
                                          icon: Images.support,
                                          title:
                                              'are_you_sure_to_delete_account'
                                                  .tr,
                                          description:
                                              'it_will_remove_your_all_information'
                                                  .tr,
                                          isLogOut: true,
                                          onYesPressed: () =>
                                              profileController.deleteUser(),
                                        ),
                                        useSafeArea: false);
                                  },
                                )
                              : const SizedBox(),
                          SizedBox(
                              height: isLoggedIn
                                  ? Dimensions.paddingSizeSmall
                                  : 0),
                          isLoggedIn
                              ? ProfileButtonWidget(
                                  icon: Icons.logout,
                                  title: 'Logout'.tr,
                                  iconImage: Images.profileDelete,
                                  color: Theme.of(context).colorScheme.error,
                                  onTap: () {
                                    Get.dialog(
                                        ConfirmationDialog(
                                            icon: Images.support,
                                            description:
                                                'are_you_sure_to_logout'.tr,
                                            isLogOut: true,
                                            onYesPressed: () async {
                                              Get.find<AuthController>()
                                                  .resetOtpView();
                                              Get.find<ProfileController>()
                                                  .clearUserInfo();
                                              Get.find<AuthController>()
                                                  .socialLogout();
                                              Get.find<CartController>()
                                                  .clearCartList(
                                                      canRemoveOnline: false);
                                              Get.find<FavouriteController>()
                                                  .removeFavourite();
                                              await Get.find<AuthController>()
                                                  .clearSharedData();
                                              Get.find<HomeController>()
                                                  .forcefullyNullCashBackOffers();
                                              Get.find<TaxiCartController>()
                                                  .getCarCartList();
                                              SharedPreferences prefs =
                                                  await SharedPreferences
                                                      .getInstance();
                                              prefs.clear();
                                              //logout from service module
                                              Get.find<
                                                      ServiceAuthController>()
                                                  .clearSharedData();
                                              Get.find<
                                                      ServiceAuthController>()
                                                  .googleLogout();
                                              Get.find<
                                                      ServiceAuthController>()
                                                  .signOutWithFacebook();
                                              Get.find<
                                                      ServiceAuthController>()
                                                  .signOutWithFacebook();
                                              //main app route to intial
                                              Get.offAllNamed(RouteHelper
                                                  .getInitialRoute());
                                            }),
                                        useSafeArea: false);
                                  },
                                )
                              : const SizedBox(),
                          SizedBox(
                              height: isLoggedIn
                                  ? Dimensions.paddingSizeLarge
                                  : 0),
                          Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text('${'version'.tr}:',
                                    style: robotoRegular.copyWith(
                                        fontSize:
                                            Dimensions.fontSizeExtraSmall)),
                                const SizedBox(
                                    width: Dimensions.paddingSizeExtraSmall),
                                Text(
                                    AppConstants.appVersion
                                        .toStringAsFixed(1),
                                    style: robotoMedium.copyWith(
                                        fontSize:
                                            Dimensions.fontSizeExtraSmall)),
                              ]),
                        ]),
                      ),
                    ),
                  ),
                ],
              ]);
      }),
    );
  }
}
