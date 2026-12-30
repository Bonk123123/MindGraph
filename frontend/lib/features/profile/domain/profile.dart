final class Profile {
  const Profile({
    required this.id,
    required this.username,
    required this.email,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String username;
  final String email;
  final DateTime createdAt;
  final DateTime updatedAt;
}

final class AccountSettings {
  const AccountSettings({
    required this.userId,
    required this.language,
    required this.timezone,
    required this.createdAt,
    required this.updatedAt,
  });

  final String userId;
  final String language;
  final String timezone;
  final DateTime createdAt;
  final DateTime updatedAt;
}

typedef Account = ({Profile profile, AccountSettings settings});
