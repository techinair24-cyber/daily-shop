import 'package:flutter/material.dart';

import '../theme/brand_mark.dart';
import 'auth_service.dart';

enum _AuthMode { phone, email }

const _authInk = Color(0xFF17243A);
const _authBlue = Color(0xFF1660E7);
const _authGreen = Color(0xFF2E7D32);
const _authOrange = Color(0xFFF57C00);
const _authMuted = Color(0xFF667085);

class SignInPage extends StatefulWidget {
  const SignInPage({
    required this.authService,
    this.popOnSuccess = false,
    this.showCloseButton = false,
    super.key,
  });

  final AuthService authService;
  final bool popOnSuccess;
  final bool showCloseButton;

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _phoneController = TextEditingController();
  final _otpController = TextEditingController();

  _AuthMode _mode = _AuthMode.phone;
  bool _creatingAccount = false;
  bool _busy = false;
  String? _verificationId;
  int? _resendToken;
  String? _statusText;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _phoneController.dispose();
    _otpController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF6F7FB),
      appBar: widget.showCloseButton
          ? AppBar(
              backgroundColor: const Color(0xFFF4F6FA),
              elevation: 0,
              scrolledUnderElevation: 0,
              leading: IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              title: const Text(
                'Sign in',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            )
          : null,
      body: SafeArea(
        top: !widget.showCloseButton,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _HeaderPanel(),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(color: const Color(0xFFE5EAF2)),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x0F101828),
                      blurRadius: 22,
                      offset: Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _ModeSwitcher(
                      mode: _mode,
                      creatingAccount: _creatingAccount,
                      onModeChanged: (mode) {
                        setState(() {
                          _mode = mode;
                          _statusText = null;
                        });
                      },
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Choose a login method',
                      style: TextStyle(
                        color: _authInk,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Use the method that feels fastest for you right now.',
                      style: TextStyle(
                        color: _authMuted,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 16),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: _mode == _AuthMode.phone
                          ? _buildPhoneCard()
                          : _buildEmailCard(),
                    ),
                    const SizedBox(height: 14),
                    _buildGoogleCard(),
                    if (_statusText != null) ...[
                      const SizedBox(height: 14),
                      _StatusPanel(message: _statusText!),
                    ],
                    if (widget.showCloseButton) ...[
                      const SizedBox(height: 14),
                      TextButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        style: TextButton.styleFrom(
                          foregroundColor: _authMuted,
                          padding: EdgeInsets.zero,
                        ),
                        child: const Text('Continue browsing for now'),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPhoneCard() {
    final codeRequested = _verificationId != null;

    return _AuthPanel(
      key: const ValueKey('phone-card'),
      title: 'Phone number login',
      subtitle: codeRequested
          ? 'Enter the 6-digit OTP sent to your mobile number.'
          : 'Use OTP for the quickest sign-in and repeat checkout.',
      accent: _authGreen,
      leading: const _PanelLead(
        icon: Icons.sms_outlined,
        color: _authGreen,
      ),
      child: Column(
        children: [
          _FieldGroup(
            label: 'Mobile number',
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 16,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFECF7EF),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Text(
                    '+91',
                    style: TextStyle(
                      color: _authGreen,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _phoneController,
                    keyboardType: TextInputType.phone,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                    decoration: const InputDecoration(
                      hintText: 'Enter mobile number',
                      filled: false,
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 0,
                        vertical: 14,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (codeRequested) ...[
            const SizedBox(height: 14),
            _FieldGroup(
              label: 'OTP code',
              child: TextField(
                controller: _otpController,
                keyboardType: TextInputType.number,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 4,
                ),
                decoration: const InputDecoration(
                  hintText: '6-digit verification code',
                  prefixIcon: Icon(Icons.lock_outline_rounded),
                ),
              ),
            ),
          ],
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: _busy
                      ? null
                      : codeRequested
                          ? _handleVerifyOtp
                          : _handleSendOtp,
                  style: FilledButton.styleFrom(
                    backgroundColor: _authGreen,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  child: Text(
                    _busy
                        ? 'Please wait...'
                        : codeRequested
                            ? 'Verify and continue'
                            : 'Send OTP code',
                  ),
                ),
              ),
              if (codeRequested) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy ? null : _handleSendOtp,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _authGreen,
                      side: const BorderSide(color: Color(0x332E7D32)),
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    child: const Text('Resend code'),
                  ),
                ),
              ],
            ],
          ),
          if (!codeRequested) ...[
            const SizedBox(height: 12),
            const _AuthNote(
              message: 'If Google verification opens, complete it and return to the app.',
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEmailCard() {
    return _AuthPanel(
      key: const ValueKey('email-card'),
      title: _creatingAccount ? 'Create account' : 'Email login',
      subtitle: _creatingAccount
          ? 'Create a reusable Daily Shop account for repeat customers.'
          : 'Use email and password for a standard customer sign-in.',
      accent: _authOrange,
      leading: Icon(
        _creatingAccount ? Icons.person_add_alt_1_rounded : Icons.alternate_email_rounded,
        color: _authOrange,
      ),
      child: Column(
        children: [
          _FieldGroup(
            label: 'Email address',
            child: TextField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                hintText: 'name@example.com',
                prefixIcon: Icon(Icons.alternate_email_rounded),
              ),
            ),
          ),
          const SizedBox(height: 14),
          _FieldGroup(
            label: 'Password',
            child: TextField(
              controller: _passwordController,
              obscureText: true,
              decoration: const InputDecoration(
                hintText: 'Minimum 6 characters',
                prefixIcon: Icon(Icons.lock_outline_rounded),
              ),
            ),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _busy ? null : _handleEmailAuth,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFF57C00),
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(56),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            child: Text(
              _busy
                  ? 'Please wait...'
                  : _creatingAccount
                      ? 'Create account'
                      : 'Sign in with email',
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() => _creatingAccount = !_creatingAccount),
            child: Text(
              _creatingAccount
                  ? 'Already have an account? Sign in'
                  : 'Need an account? Create one',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGoogleCard() {
    return _AuthPanel(
      title: 'Google login',
      subtitle: 'One tap sign-in for a faster checkout flow.',
      accent: _authBlue,
      leading: const _GoogleGlyph(),
      child: OutlinedButton.icon(
        onPressed: _busy ? null : _handleGoogleSignIn,
        icon: const _GoogleGlyph(compact: true),
        label: Text(_busy ? 'Please wait...' : 'Continue with Google'),
        style: OutlinedButton.styleFrom(
          foregroundColor: _authInk,
          backgroundColor: const Color(0xFFF7F9FC),
          minimumSize: const Size.fromHeight(56),
          side: const BorderSide(color: Color(0xFFE0E6EF)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      ),
    );
  }

  Future<void> _handleEmailAuth() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();
    if (email.isEmpty || password.isEmpty) {
      _showFeedback('Enter both email and password.');
      return;
    }

    await _performAction(() async {
      if (_creatingAccount) {
        await widget.authService.registerWithEmail(
          email: email,
          password: password,
        );
        _completeAuth('Account created and signed in.');
      } else {
        await widget.authService.signInWithEmail(
          email: email,
          password: password,
        );
        _completeAuth('Signed in successfully.');
      }
    });
  }

  Future<void> _handleGoogleSignIn() async {
    await _performAction(() async {
      _showInlineStatus('Opening Google sign-in...');
      await widget.authService.signInWithGoogle();
      _completeAuth('Google sign-in successful.');
    });
  }

  Future<void> _handleSendOtp() async {
    final normalizedPhone = _normalizeIndianPhone(_phoneController.text);
    if (normalizedPhone == null) {
      _showFeedback('Enter a valid Indian mobile number.');
      return;
    }

    await _performAction(() async {
      _showInlineStatus('Starting phone verification...');
      await widget.authService.sendOtp(
        phoneNumber: normalizedPhone,
        forceResendingToken: _verificationId == null ? null : _resendToken,
        onCodeSent: (verificationId, resendToken) {
          if (!mounted) {
            return;
          }
          setState(() {
            _verificationId = verificationId;
            _resendToken = resendToken ?? _resendToken;
            _otpController.clear();
            _statusText = 'OTP sent to $normalizedPhone';
          });
        },
        onCodeAutoRetrievalTimeout: (verificationId) {
          if (!mounted) {
            return;
          }
          setState(() {
            _verificationId ??= verificationId;
            _statusText = 'Auto verification timed out. Enter the OTP manually.';
          });
        },
        onFailure: (message) {
          if (!mounted) {
            return;
          }
          setState(() {
            _statusText = message;
          });
        },
        onVerified: (_) => _completeAuth('Phone number verified and signed in.'),
      );
    });
  }

  Future<void> _handleVerifyOtp() async {
    final verificationId = _verificationId;
    final code = _otpController.text.trim();
    if (verificationId == null || code.length < 6) {
      _showFeedback('Enter the 6-digit OTP code.');
      return;
    }

    await _performAction(() async {
      await widget.authService.verifyOtp(
        verificationId: verificationId,
        smsCode: code,
      );
      _completeAuth('Phone number verified and signed in.');
    });
  }

  Future<void> _performAction(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } on AuthActionException catch (error) {
      _showFeedback(error.message);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  void _showInlineStatus(String message) {
    if (!mounted) {
      return;
    }
    setState(() => _statusText = message);
  }

  void _completeAuth(String message) {
    if (!mounted) {
      return;
    }

    if (widget.popOnSuccess && Navigator.of(context).canPop()) {
      Navigator.of(context).pop(true);
      return;
    }

    _showFeedback(message);
  }

  void _showFeedback(String message) {
    if (!mounted) {
      return;
    }
    setState(() => _statusText = message);
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String? _normalizeIndianPhone(String rawValue) {
    final digits = rawValue.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length == 10) {
      return '+91$digits';
    }
    if (digits.length == 11 && digits.startsWith('0')) {
      return '+91${digits.substring(1)}';
    }
    if (digits.length == 12 && digits.startsWith('91')) {
      return '+$digits';
    }
    return null;
  }
}

class _HeaderPanel extends StatelessWidget {
  const _HeaderPanel();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF0F4DBA),
            Color(0xFF1660E7),
          ],
        ),
        borderRadius: BorderRadius.circular(30),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A1660E7),
            blurRadius: 28,
            offset: Offset(0, 16),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const BrandMark(size: 64, showWordmark: true, wordmarkColor: Colors.white),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0x1FFFFFFF),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  'DAILY SHOP',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Text(
            'WELCOME BACK',
            style: TextStyle(
              color: Color(0xFFD8E5FF),
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Sign in to place orders, track deliveries, and keep your shopping synced.',
            style: TextStyle(
              color: Colors.white,
              fontSize: 30,
              fontWeight: FontWeight.w800,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Phone OTP is fastest, email is familiar, and Google is one tap. Choose whatever feels easiest.',
            style: TextStyle(
              color: Color(0xFFDCE7FF),
              height: 1.5,
            ),
          ),
          const SizedBox(height: 18),
          const Row(
            children: [
              Expanded(
                child: _FeatureTile(
                  icon: Icons.lock_outline_rounded,
                  title: 'Safe login',
                  detail: 'Firebase secured',
                  dark: true,
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: _FeatureTile(
                  icon: Icons.receipt_long_rounded,
                  title: 'Track orders',
                  detail: 'See purchases later',
                  dark: true,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ModeSwitcher extends StatelessWidget {
  const _ModeSwitcher({
    required this.mode,
    required this.creatingAccount,
    required this.onModeChanged,
  });

  final _AuthMode mode;
  final bool creatingAccount;
  final ValueChanged<_AuthMode> onModeChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F6FA),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Expanded(
            child: _SwitchButton(
              label: 'Phone OTP',
              selected: mode == _AuthMode.phone,
              onTap: () => onModeChanged(_AuthMode.phone),
            ),
          ),
          Expanded(
            child: _SwitchButton(
              label: creatingAccount ? 'Create account' : 'Email',
              selected: mode == _AuthMode.email,
              onTap: () => onModeChanged(_AuthMode.email),
            ),
          ),
        ],
      ),
    );
  }
}

class _SwitchButton extends StatelessWidget {
  const _SwitchButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF1660E7) : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : const Color(0xFF667085),
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _AuthPanel extends StatelessWidget {
  const _AuthPanel({
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.child,
    this.leading,
    super.key,
  });

  final String title;
  final String subtitle;
  final Color accent;
  final Widget child;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFE5EAF2)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F101828),
            blurRadius: 22,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (leading != null)
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    alignment: Alignment.center,
                    child: leading,
                  ),
                if (leading != null) const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.titleLarge),
                      const SizedBox(height: 6),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            child,
          ],
        ),
      ),
    );
  }
}

class _PanelLead extends StatelessWidget {
  const _PanelLead({
    required this.icon,
    required this.color,
  });

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Icon(icon, color: color);
  }
}

class _FieldGroup extends StatelessWidget {
  const _FieldGroup({
    required this.label,
    required this.child,
  });

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: _authInk,
            fontWeight: FontWeight.w700,
            fontSize: 13,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: const Color(0xFFF7F9FC),
            borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFE1E7F0)),
        ),
        child: child,
        ),
      ],
    );
  }
}

class _AuthNote extends StatelessWidget {
  const _AuthNote({
    required this.message,
  });

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F9FC),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded, size: 16, color: _authMuted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: _authMuted,
                fontSize: 12,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GoogleGlyph extends StatelessWidget {
  const _GoogleGlyph({
    this.compact = false,
  });

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: compact ? 18 : 22,
      height: compact ? 18 : 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFFE1E7F0)),
      ),
      child: Text(
        'G',
        style: TextStyle(
          color: _authBlue,
          fontSize: compact ? 11 : 13,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _FeatureTile extends StatelessWidget {
  const _FeatureTile({
    required this.icon,
    required this.title,
    required this.detail,
    this.dark = false,
  });

  final IconData icon;
  final String title;
  final String detail;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: dark ? const Color(0x16FFFFFF) : const Color(0xFFF7F9FC),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: dark ? Colors.white : _authBlue, size: 20),
          const SizedBox(height: 12),
          Text(
            title,
            style: TextStyle(
              color: dark ? Colors.white : _authInk,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            detail,
            style: TextStyle(
              color: dark ? const Color(0xFFDCE7FF) : _authMuted,
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusPanel extends StatelessWidget {
  const _StatusPanel({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFF2C3A0)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.info_outline_rounded,
            color: _authOrange,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: _authInk,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
