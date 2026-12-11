class AuthValidators {
  AuthValidators._();

  /// List of trusted consumer email domains
  static const Set<String> _trustedConsumerDomains = {
    'gmail.com',
    'googlemail.com',
    'outlook.com',
    'hotmail.com',
    'live.com',
    'msn.com',
    'yahoo.com',
    'icloud.com',
    'proton.me',
    'protonmail.com',
  };

  /// Common disposable or temporary email domains to explicitly block
  static const Set<String> _disposableDomains = {
    'tempmail.com',
    'temp-mail.org',
    'guerrillamail.com',
    '10minutemail.com',
    'mailinator.com',
    'throwawaymail.com',
    'sharklasers.com',
    'yopmail.com',
    'dispostable.com',
    'getairmail.com',
    'trashmail.com',
  };

  /// Validates email format and strictly verifies trusted domains
  static String? validateEmail(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Email address is required.';
    }

    final email = value.trim().toLowerCase();
    final emailRegex = RegExp(
      r'^[a-zA-Z0-9.!#$%&’*+/=?^_`{|}~-]+@[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+$',
    );

    if (!emailRegex.hasMatch(email)) {
      return 'Please enter a valid email address.';
    }

    final parts = email.split('@');
    if (parts.length != 2) {
      return 'Invalid email format.';
    }

    final domain = parts[1];

    if (_disposableDomains.contains(domain)) {
      return 'Disposable and temporary email domains are not allowed.';
    }

    final isTrustedConsumer = _trustedConsumerDomains.contains(domain);
    final isAcademicOrOrg = domain.endsWith('.edu') ||
        domain.endsWith('.ac.in') ||
        domain.endsWith('.edu.in') ||
        domain.endsWith('.org');

    if (!isTrustedConsumer && !isAcademicOrOrg) {
      return 'Please use a trusted email provider (@gmail.com, @outlook.com, or academic .edu).';
    }

    return null;
  }

  /// Validates alphanumeric usernames
  static String? validateUsername(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Username is required.';
    }

    final username = value.trim();
    if (username.length < 3 || username.length > 24) {
      return 'Username must be between 3 and 24 characters.';
    }

    final usernameRegex = RegExp(r'^[a-zA-Z0-9_.]+$');
    if (!usernameRegex.hasMatch(username)) {
      return 'Only letters, numbers, underscores, and dots are allowed.';
    }

    return null;
  }

  /// Validates password complexity
  static String? validatePassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Password is required.';
    }

    if (value.length < 6) {
      return 'Password must be at least 6 characters.';
    }

    return null;
  }

  /// Validates password confirmation match
  static String? validateConfirmPassword(String? value, String password) {
    if (value == null || value.isEmpty) {
      return 'Please confirm your password.';
    }

    if (value != password) {
      return 'Passwords do not match.';
    }

    return null;
  }
}