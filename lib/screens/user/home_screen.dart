import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../models/category_model.dart';
import '../../models/product_model.dart';
import '../../services/api_service.dart';
import '../../services/auth_service.dart';
import '../../services/cart_service.dart';
import '../../utils/app_colors.dart';
import '../../widgets/product_card.dart';
import '../notifications_screen.dart';
import 'cart_screen.dart';
import 'order_screen.dart';
import 'product_detail_screen.dart';
import 'profile_screen.dart';

class UserHomeScreen extends StatefulWidget {
  final int initialIndex;

  const UserHomeScreen({super.key, this.initialIndex = 0});

  @override
  State<UserHomeScreen> createState() => _UserHomeScreenState();
}

class _UserHomeScreenState extends State<UserHomeScreen> {
  int _currentIndex = 0;

  /// Dinaikkan setiap kali tab Pesanan dibuka supaya daftar pesanan selalu
  /// diambil ulang, termasuk tepat setelah checkout berhasil.
  int _ordersRefreshToken = 0;

  List<ProductModel> _products = [];
  List<CategoryModel> _categories = [];

  int? _selectedCategoryId;
  String _searchQuery = '';

  bool _isLoading = true;
  String? _errorMessage;

  final TextEditingController _searchController = TextEditingController();

  Timer? _searchDebounce;

  int _catalogRequestId = 0;

  /// Fallback kalau backend belum mengirim event socket untuk kategori.
  /// Tetap membuat filter kategori ikut berubah tanpa refresh manual.
  Timer? _categoryRefreshTimer;

  @override
  void initState() {
    super.initState();

    _currentIndex = widget.initialIndex;

    _searchController.addListener(() {
      if (mounted) {
        setState(() {});
      }
    });

    ApiService.addRealtimeListener(_onRealtime);

    _categoryRefreshTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) _fetchCatalog(silent: true);
    });

    _fetchCatalog();
  }

  void _onRealtime(String event) {
    if (event == 'new_product' || event == 'stock_updated') {
      _fetchCatalog(silent: true);
      return;
    }

    if (event == 'category_changed' ||
        event == 'new_category' ||
        event == 'category_created' ||
        event == 'category_updated' ||
        event == 'category_deleted') {
      _fetchCatalog(silent: true);
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _categoryRefreshTimer?.cancel();

    ApiService.removeRealtimeListener(_onRealtime);

    _searchController.dispose();

    super.dispose();
  }

  String _buildProductUrl() {
    final params = <String>[];

    if (_selectedCategoryId != null) {
      params.add('category_id=$_selectedCategoryId');
    }

    final search = _searchQuery.trim();
    if (search.isNotEmpty) {
      params.add('search=${Uri.encodeComponent(search)}');
    }

    if (params.isEmpty) return '/api/products';
    return '/api/products?${params.join('&')}';
  }

  /// `silent` dipakai untuk refresh realtime/timer supaya tidak memunculkan
  /// loading indicator penuh saat data sedang diperbarui.
  Future<void> _fetchCatalog({bool silent = false}) async {
    final requestId = ++_catalogRequestId;

    if (!mounted) return;

    if (!silent) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final results = await Future.wait([
        ApiService.get('/api/categories'),
        ApiService.get(_buildProductUrl()),
      ]);

      // Abaikan respons dari request yang sudah kedaluwarsa.
      if (!mounted || requestId != _catalogRequestId) {
        return;
      }

      final catData = results[0]['data'] as List? ?? [];
      final categories = catData.map((c) => CategoryModel.fromJson(c)).toList();
      final validIds = categories.map((c) => c.id).toSet();

      // Kategori yang sedang dipilih bisa saja dihapus admin. Kalau sudah
      // tidak ada, kembalikan filter ke "Semua" dan ambil ulang produknya.
      final selectedBefore = _selectedCategoryId;
      if (selectedBefore != null && !validIds.contains(selectedBefore)) {
        _selectedCategoryId = null;
      }

      List prodData = results[1]['data'] as List? ?? [];
      if (_selectedCategoryId != selectedBefore) {
        final retry = await ApiService.get(_buildProductUrl());
        if (!mounted || requestId != _catalogRequestId) {
          return;
        }
        prodData = retry['data'] as List? ?? [];
      }

      setState(() {
        _categories = categories;
        _products = prodData.map((p) => ProductModel.fromJson(p)).toList();
        if (!silent) _isLoading = false;
      });
    } catch (e) {
      if (!mounted || requestId != _catalogRequestId) {
        return;
      }

      if (!silent) {
        setState(() {
          _errorMessage = e.toString().replaceAll('Exception: ', '');
          _isLoading = false;
        });
      }
    }
  }

  void _onCategorySelected(int? categoryId) {
    _searchDebounce?.cancel();

    setState(() {
      _selectedCategoryId = categoryId;
      _searchQuery = _searchController.text.trim();
    });

    _fetchCatalog();
  }

  // Pencarian otomatis dengan debounce 400 ms.
  void _onSearchChanged(String query) {
    _searchDebounce?.cancel();

    _searchDebounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;

      final newQuery = query.trim();

      if (_searchQuery == newQuery) {
        return;
      }

      setState(() {
        _searchQuery = newQuery;
      });

      _fetchCatalog();
    });
  }

  // Pencarian langsung ketika pengguna menekan Enter.
  void _onSearchSubmitted(String query) {
    _searchDebounce?.cancel();

    final newQuery = query.trim();

    if (_searchQuery == newQuery) {
      return;
    }

    setState(() {
      _searchQuery = newQuery;
    });

    _fetchCatalog();
  }

  void _clearSearch() {
    _searchDebounce?.cancel();

    _searchController.clear();

    setState(() {
      _searchQuery = '';
    });

    _fetchCatalog();
  }

  Widget _buildCatalogTab() {
    final user = AuthService().currentUser;

    return Scaffold(
      backgroundColor: AppColors.warmCream,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _fetchCatalog,
          color: AppColors.forestGreen,
          child: CustomScrollView(
            slivers: [
              // Header Aplikasi
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Halo, ${user?.name ?? "Pelanggan"}!',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: AppColors.charcoal,
                            ),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            'Mau masak apa hari ini?',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.notifications_outlined,
                          color: AppColors.forestGreen,
                        ),
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const NotificationsScreen(),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),

              // Search Bar
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppColors.white,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.04),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: TextField(
                      controller: _searchController,
                      textInputAction: TextInputAction.search,
                      onChanged: _onSearchChanged,
                      onSubmitted: _onSearchSubmitted,
                      decoration: InputDecoration(
                        hintText: 'Cari sayuran atau lauk favorit...',
                        hintStyle: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textMuted,
                        ),
                        prefixIcon: const Icon(
                          Icons.search,
                          color: AppColors.forestGreen,
                          size: 20,
                        ),
                        suffixIcon: _searchController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: _clearSearch,
                              )
                            : null,
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Filter Kategori
              SliverToBoxAdapter(
                child: Container(
                  height: 52,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: const Text('Semua'),
                          selected: _selectedCategoryId == null,
                          selectedColor: AppColors.forestGreen,
                          labelStyle: TextStyle(
                            color: _selectedCategoryId == null
                                ? AppColors.white
                                : AppColors.charcoal,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                          backgroundColor: AppColors.white,
                          onSelected: (_) {
                            _onCategorySelected(null);
                          },
                        ),
                      ),
                      ..._categories.map((cat) {
                        final isSelected = _selectedCategoryId == cat.id;

                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(cat.name),
                            selected: isSelected,
                            selectedColor: AppColors.forestGreen,
                            labelStyle: TextStyle(
                              color: isSelected
                                  ? AppColors.white
                                  : AppColors.charcoal,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                            backgroundColor: AppColors.white,
                            onSelected: (_) {
                              _onCategorySelected(cat.id);
                            },
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ),

              // Judul Menu
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Text(
                    'Pilihan Menu Siap Santap',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppColors.charcoal,
                    ),
                  ),
                ),
              ),

              // Loading
              if (_isLoading)
                const SliverFillRemaining(
                  child: Center(
                    child: CircularProgressIndicator(
                      color: AppColors.forestGreen,
                    ),
                  ),
                )
              // Error
              else if (_errorMessage != null)
                SliverFillRemaining(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.wifi_off,
                            size: 48,
                            color: AppColors.error,
                          ),
                          const SizedBox(height: 12),
                          Text(_errorMessage!, textAlign: TextAlign.center),
                          const SizedBox(height: 16),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.forestGreen,
                            ),
                            onPressed: _fetchCatalog,
                            child: const Text(
                              'Muat Ulang',
                              style: TextStyle(color: Colors.white),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              // Produk Kosong
              else if (_products.isEmpty)
                const SliverFillRemaining(
                  child: Center(
                    child: Text(
                      'Tidak ada menu yang sesuai kriteria.',
                      style: TextStyle(color: AppColors.textMuted),
                    ),
                  ),
                )
              // Grid Produk
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 14,
                          childAspectRatio: 0.72,
                        ),
                    delegate: SliverChildBuilderDelegate((context, index) {
                      final product = _products[index];

                      return ProductCard(
                        product: product,
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  ProductDetailScreen(product: product),
                            ),
                          ).then((_) {
                            if (mounted) {
                              _fetchCatalog();
                            }
                          });
                        },
                        onAddToCart: () {
                          CartService().addToCart(product);

                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                '${product.name} dimasukkan ke keranjang.',
                              ),
                              backgroundColor: AppColors.forestGreen,
                              duration: const Duration(seconds: 1),
                            ),
                          );
                        },
                      );
                    }, childCount: _products.length),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: [
          _buildCatalogTab(),
          CartScreen(
            onBrowseProducts: () {
              setState(() {
                _currentIndex = 0;
              });
            },
            onViewOrders: () {
              setState(() {
                _ordersRefreshToken++;
                _currentIndex = 2;
              });
            },
          ),
          UserOrderScreen(refreshToken: _ordersRefreshToken),
          const ProfileScreen(),
        ],
      ),
      bottomNavigationBar: AnimatedBuilder(
        animation: CartService(),
        builder: (context, child) {
          final cartCount = CartService().totalItemCount;

          return BottomNavigationBar(
            currentIndex: _currentIndex,
            onTap: (index) {
              setState(() {
                _currentIndex = index;
                if (index == 2) {
                  _ordersRefreshToken++;
                }
              });

              if (index == 0) {
                _fetchCatalog();
              }
            },
            selectedItemColor: AppColors.forestGreen,
            unselectedItemColor: AppColors.textMuted,
            backgroundColor: AppColors.white,
            type: BottomNavigationBarType.fixed,
            selectedFontSize: 12,
            unselectedFontSize: 12,
            items: [
              const BottomNavigationBarItem(
                icon: Icon(Icons.restaurant_menu),
                label: 'Menu',
              ),
              BottomNavigationBarItem(
                icon: Badge(
                  isLabelVisible: cartCount > 0,
                  label: Text('$cartCount'),
                  backgroundColor: AppColors.mutedOrange,
                  child: const Icon(Icons.shopping_cart_outlined),
                ),
                label: 'Keranjang',
              ),
              const BottomNavigationBarItem(
                icon: Icon(Icons.receipt_long_outlined),
                label: 'Pesanan',
              ),
              const BottomNavigationBarItem(
                icon: Icon(Icons.person_outline),
                label: 'Profil',
              ),
            ],
          );
        },
      ),
    );
  }
}
