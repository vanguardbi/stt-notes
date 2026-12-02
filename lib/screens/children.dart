import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:stt/screens/child_details.dart';
import 'package:stt/screens/sessions.dart';
import 'package:stt/widget/custom_appbar.dart';
import 'package:stt/widget/custom_button.dart';

class ChildrenListScreen extends StatefulWidget {
  const ChildrenListScreen({Key? key}) : super(key: key);

  @override
  State<ChildrenListScreen> createState() => _ChildrenListScreenState();
}

class _ChildrenListScreenState extends State<ChildrenListScreen> {
  final supabase = Supabase.instance.client;

  late Stream<List<Map<String, dynamic>>> _clientStream;
  Key _streamKey = UniqueKey();
  bool _isRefreshing = false;

  String _searchQuery = '';
  bool _isSearching = false;
  List<Map<String, dynamic>> _searchResults = [];
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _initStream();
  }

  void _initStream() {
    _clientStream = supabase
        .from('clients')
        .stream(primaryKey: ['ID'])
        .order('created_at', ascending: false);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  bool _isJwtError(dynamic error) {
    final errStr = error.toString().toLowerCase();
    return errStr.contains("invalidjwt") ||
        errStr.contains("expired") ||
        errStr.contains("401") ||
        errStr.contains("unauthorized") ||
        errStr.contains("jwt");
  }

  Future<void> _handleSessionExpired() async {
    if (_isRefreshing) return;
    _isRefreshing = true;

    debugPrint("JWT Expired detected. Refreshing session...");

    try {
      await supabase.auth.refreshSession();
      if (mounted) {
        setState(() {
          _initStream();
          _streamKey = UniqueKey();
          _isRefreshing = false;
        });
        debugPrint("Session refreshed and stream restarted.");
      }
    } catch (e) {
      debugPrint("Failed to refresh session: $e");
      if (mounted) {
        setState(() => _isRefreshing = false);
      }
    }
  }

  void _onSearchChanged(String query) {
    if (_debounce?.isActive ?? false) _debounce!.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      _searchClients(query);
    });
  }

  /// Search logic (Future-based)
  Future<void> _searchClients(String query) async {
    if (!mounted) return;
    setState(() {
      _searchQuery = query;
      _isSearching = query.isNotEmpty;
    });

    if (query.isEmpty) return;

    try {
      final response = await supabase
          .from('clients')
          .select()
          .or('First Name.ilike.%$query%,Last Name.ilike.%$query%,child_name.ilike.%$query%,parent_name.ilike.%$query%')
          .order('created_at', ascending: false)
          .limit(50);

      if (mounted) {
        setState(() {
          _searchResults = List<Map<String, dynamic>>.from(response);
        });
      }
    } catch (e) {
      if (_isJwtError(e)) {
        await supabase.auth.refreshSession();
        _searchClients(query);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: CustomAppBar(title: 'Clients', showBack: true),
      body: Column(
        children: [
          // Search UI
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
              ),
              child: TextField(
                style: const TextStyle(fontSize: 14),
                cursorColor: Colors.black,
                onChanged: _onSearchChanged,
                decoration: InputDecoration(
                  hintText: 'Search',
                  hintStyle: TextStyle(color: Colors.grey[400], fontSize: 14),
                  prefixIcon: Icon(Icons.search, color: Colors.grey[400], size: 20),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
              ),
            ),
          ),

          // List UI
          Expanded(
            child: _isSearching ? _buildSearchResults() : _buildStreamList(),
          ),

          // Navigation Button
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: SizedBox(
              width: double.infinity,
              child: CustomButton(
                text: 'See All Sessions',
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const SessionsScreen()),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStreamList() {
    return StreamBuilder<List<Map<String, dynamic>>>(
      key: _streamKey,
      stream: _clientStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          if (_isJwtError(snapshot.error)) {
            _handleSessionExpired();
            return _loadingState();
          }
          return _errorState();
        }

        if (!snapshot.hasData) {
          return _loadingState();
        }

        final children = snapshot.data!;
        if (children.isEmpty) {
          return _emptyState(
            icon: Icons.child_care,
            message: 'No clients added yet',
          );
        }

        return _buildList(children);
      },
    );
  }

  Widget _buildSearchResults() {
    if (_searchQuery.isNotEmpty && _searchResults.isEmpty) {
      return _emptyState(
        icon: Icons.search_off,
        message: 'No clients found',
      );
    }
    return _buildList(_searchResults);
  }

  Widget _buildList(List<Map<String, dynamic>> data) {
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: data.length,
      itemBuilder: (context, index) {
        final childData = data[index];
        final String firstName = childData['First Name'] ?? '';
        final String lastName = childData['Last Name'] ?? '';
        final fullName = '$firstName $lastName'.trim();
        final String parentName = childData['parent_name'] ?? '';
        final childName = fullName.isNotEmpty ? fullName : (parentName.isNotEmpty ? '$parentName (parent)' : 'Unknown');

        DateTime? createdAt;
        if (childData['created_at'] != null) {
          createdAt = DateTime.tryParse(childData['created_at']);
        }
        final dateStr = createdAt == null ? '' : '${createdAt.day}/${createdAt.month}/${createdAt.year}';

        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
            ),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              leading: CircleAvatar(
                radius: 20,
                backgroundColor: const Color(0xFF00C4B3),
                child: Text(
                  childName.isNotEmpty ? childName[0].toUpperCase() : '?',
                  style: const TextStyle(color: Colors.black87, fontSize: 16, fontWeight: FontWeight.w500),
                ),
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
                    builder: (_) => ChildDetailsScreen(
                      childId: childData['ID'],
                      childName: childName,
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _loadingState() {
    return const Center(
      child: CircularProgressIndicator(
        valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF00C4B3)),
      ),
    );
  }

  Widget _errorState() {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(20.0),
        child: Text(
          'Something went wrong while loading clients.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.red),
        ),
      ),
    );
  }

  Widget _emptyState({required IconData icon, required String message}) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 64, color: Colors.grey[400]),
          const SizedBox(height: 16),
          Text(
            message,
            style: TextStyle(fontSize: 16, color: Colors.grey[600]),
          ),
        ],
      ),
    );
  }
}
