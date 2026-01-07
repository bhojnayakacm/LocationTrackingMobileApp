/// Location Record Model
///
/// Represents a single GPS location capture that will be synced to Salesforce.
/// Maps directly to the Apex REST API payload structure.
class LocationRecord {
  final int? id;
  final String executiveId;
  final double latitude;
  final double longitude;
  final DateTime timestamp;
  final bool isSynced;
  final int retryCount;
  final String? errorMessage;

  LocationRecord({
    this.id,
    required this.executiveId,
    required this.latitude,
    required this.longitude,
    required this.timestamp,
    this.isSynced = false,
    this.retryCount = 0,
    this.errorMessage,
  });

  /// Create from database row
  factory LocationRecord.fromMap(Map<String, dynamic> map) {
    return LocationRecord(
      id: map['id'] as int?,
      executiveId: map['executive_id'] as String,
      latitude: map['latitude'] as double,
      longitude: map['longitude'] as double,
      timestamp: DateTime.parse(map['timestamp'] as String),
      isSynced: (map['is_synced'] as int) == 1,
      retryCount: map['retry_count'] as int? ?? 0,
      errorMessage: map['error_message'] as String?,
    );
  }

  /// Convert to database row
  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'executive_id': executiveId,
      'latitude': latitude,
      'longitude': longitude,
      'timestamp': timestamp.toIso8601String(),
      'is_synced': isSynced ? 1 : 0,
      'retry_count': retryCount,
      'error_message': errorMessage,
    };
  }

  /// Convert to Salesforce API JSON format
  /// Matches: {"executiveId": "005...", "latitude": 28.6139, "longitude": 77.2090, "timestamp": "2025-09-22 10:00:00"}
  Map<String, dynamic> toSalesforceJson() {
    return {
      'executiveId': executiveId,
      'latitude': latitude,
      'longitude': longitude,
      'timestamp': _formatSalesforceTimestamp(timestamp),
    };
  }

  /// Format timestamp for Salesforce: "YYYY-MM-DD HH:MM:SS"
  String _formatSalesforceTimestamp(DateTime dt) {
    return '${dt.year.toString().padLeft(4, '0')}-'
        '${dt.month.toString().padLeft(2, '0')}-'
        '${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:'
        '${dt.minute.toString().padLeft(2, '0')}:'
        '${dt.second.toString().padLeft(2, '0')}';
  }

  /// Create a copy with modified fields
  LocationRecord copyWith({
    int? id,
    String? executiveId,
    double? latitude,
    double? longitude,
    DateTime? timestamp,
    bool? isSynced,
    int? retryCount,
    String? errorMessage,
  }) {
    return LocationRecord(
      id: id ?? this.id,
      executiveId: executiveId ?? this.executiveId,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      timestamp: timestamp ?? this.timestamp,
      isSynced: isSynced ?? this.isSynced,
      retryCount: retryCount ?? this.retryCount,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }

  @override
  String toString() {
    return 'LocationRecord(id: $id, executiveId: $executiveId, '
        'lat: $latitude, lng: $longitude, synced: $isSynced)';
  }
}
