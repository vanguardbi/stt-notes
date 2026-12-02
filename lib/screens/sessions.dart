import 'dart:async';
import 'package:flutter/material.dart';
import 'package:stt/screens/session_details.dart';
import 'package:stt/widget/custom_appbar.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SessionsScreen extends StatefulWidget {
  const SessionsScreen({Key? key}) : super(key: key);

  @override
  State<SessionsScreen> createState() => _SessionsScreenState();
}

class _SessionsScreenState extends State<SessionsScreen> {
  final supabase = Supabase.instance.client;
  final TextEditingController _searchController = TextEditingController();

  List<Map<String, dynamic>> _sessions = [];
  bool _isLoading = true;
  String _searchQuery = '';
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _fetchSessions();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  /// 🔍 Fetch Sessions with Joined Client Data
  /// This bypasses the 1,000 record stream limit and joins the client name automatically
  Future<void> _fetchSessions([String query = '']) async {
    if (!mounted) return;
    setState(() => _isLoading = true);

    try {
      // We perform a JOIN. This gets session data AND the related client's name in 1 request.
      var request = supabase.from('sessions').select('''
        *,
        clients!inner (
          parent_name,
          "First Name",
          "Last Name"
        )
      ''');

      // Server-side filtering: search client names directly in the DB
      if (query.isNotEmpty) {
        request = request.or(
          'parent_name.ilike.%$query%,"First Name".ilike.%$query%,"Last Name".ilike.%$query%',
          referencedTable: 'clients',
        );
      }

      final data = await request
          .order('created_at', ascending: false)
          .limit(200); // Fetch top 200 matches

      if (mounted) {
        setState(() {
          _sessions = List<Map<String, dynamic>>.from(data);
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Error fetching sessions: $e');

      // Handle Session Expiry (JWT)
      if (e.toString().contains("InvalidJWTToken") || e.toString().contains("expired")) {
        await supabase.auth.refreshSession();
        _fetchSessions(query); // Retry once after refresh
      } else {
        if (mounted) setState(() => _isLoading = false);
      }
    }
  }

  void _onSearchChanged(String value) {
    if (_debounce?.isActive ?? false) _debounce!.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      _fetchSessions(value);
    });
  }

  Color _getStatusColor(String status) {
    switch (status) {
      case 'error': return Colors.red;
      case 'loading': return Colors.orange;
      case 'completed': return Colors.green;
      case 'pending': return Colors.blue;
      default: return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: CustomAppBar(
        title: 'Sessions',
        showBack: true,
      ),
      body: Column(
        children: [
          // 🔎 Search Bar
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
              ),
              child: TextField(
                controller: _searchController,
                onChanged: _onSearchChanged,
                style: const TextStyle(fontSize: 14),
                cursorColor: Colors.black,
                decoration: InputDecoration(
                  hintText: 'Search by client name...',
                  hintStyle: TextStyle(color: Colors.grey[400], fontSize: 14),
                  prefixIcon: Icon(Icons.search, color: Colors.grey[400], size: 20),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                    icon: Icon(Icons.clear, color: Colors.grey[400], size: 20),
                    onPressed: () {
                      _searchController.clear();
                      _fetchSessions();
                    },
                  )
                      : null,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
              ),
            ),
          ),

          // 📋 Sessions List
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: Color(0xFF00C4B3)))
                : RefreshIndicator(
              onRefresh: () => _fetchSessions(_searchController.text),
              child: _sessions.isEmpty
                  ? _buildEmptyState()
                  : ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: _sessions.length,
                itemBuilder: (context, index) {
                  final sessionData = _sessions[index];

                  // Extract joined client data
                  final client = sessionData['clients'];
                  final String firstName = client?['First Name'] ?? '';
                  final String lastName = client?['Last Name'] ?? '';
                  final String childFullName = client?['child_name'] ?? '';

                  final childName = ('$firstName $lastName'.trim().isNotEmpty)
                      ? '$firstName $lastName'.trim()
                      : (childFullName.isNotEmpty ? childFullName : 'Unknown Client');

                  // Logic for Status
                  final bool isError = sessionData['generating_report_error'] ?? false;
                  final bool isLoadingReport = sessionData['generating_report'] ?? false;
                  final String? audioUrl = sessionData['audio_url'];
                  final List? tracks = sessionData['tracks'];

                  String status = 'initial';
                  if (isLoadingReport) status = 'loading';
                  else if (audioUrl != null && audioUrl.isNotEmpty) status = 'completed';
                  else if (tracks != null && tracks.isNotEmpty) status = 'pending';
                  else if (isError) status = 'error';

                  final DateTime createdAt = DateTime.parse(sessionData['created_at']);
                  final dateStr = '${createdAt.day}/${createdAt.month}/${createdAt.year}';

                  return _buildSessionCard(sessionData, childName, dateStr, status);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSessionCard(Map<String, dynamic> sessionData, String childName, String dateStr, String status) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
        ),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          leading: Stack(
            children: [
              const CircleAvatar(
                radius: 20,
                backgroundColor: Color(0xFF00C4B3),
                child: Icon(Icons.mic, color: Colors.black87, size: 20),
              ),
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  height: 12,
                  width: 12,
                  decoration: BoxDecoration(
                    color: _getStatusColor(status),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                ),
              ),
            ],
          ),
          title: Text(
            childName,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: Colors.black87),
          ),
          trailing: Text(
            dateStr,
            style: TextStyle(fontSize: 12, color: Colors.grey[600]),
          ),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => SessionDetailsScreen(sessionId: sessionData['id']),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return ListView( // Wrap in ListView so RefreshIndicator still works
      children: [
        SizedBox(height: MediaQuery.of(context).size.height * 0.2),
        Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                _searchController.text.isEmpty ? Icons.mic_none : Icons.search_off,
                size: 64,
                color: Colors.grey[400],
              ),
              const SizedBox(height: 16),
              Text(
                _searchController.text.isEmpty ? 'No sessions yet' : 'No sessions found',
                style: TextStyle(fontSize: 16, color: Colors.grey[600]),
              ),
            ],
          ),
        ),
      ],
    );
  }
}