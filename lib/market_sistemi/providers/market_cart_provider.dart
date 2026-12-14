import 'package:flutter/foundation.dart';
import '../models/market_models.dart';

class MarketCartProvider with ChangeNotifier {
  MarketStore? _activeStore;
  final Map<String, MarketCartItem> _items = {};

  MarketStore? get activeStore => _activeStore;
  Map<String, MarketCartItem> get items => Map.unmodifiable(_items);
  List<MarketCartItem> get itemList => _items.values.toList();

  bool get isEmpty => _items.isEmpty;

  int get totalItemCount =>
      _items.values.fold(0, (sum, item) => sum + item.quantity);

  double get subtotal =>
      _items.values.fold(0.0, (sum, item) => sum + item.lineTotal);

  double get deliveryFee {
    final store = _activeStore;
    if (store == null || _items.isEmpty) return 0;
    if (store.freeDeliveryOver > 0 && subtotal >= store.freeDeliveryOver) {
      return 0;
    }
    return store.deliveryFee;
  }

  double get total => subtotal + deliveryFee;

  int quantityOf(String productId) => _items[productId]?.quantity ?? 0;

  bool isDifferentStore(String marketId) =>
      _activeStore != null && _items.isNotEmpty && _activeStore!.id != marketId;

  /// Sepete ürün ekler. Stok sınırını aşarsa false döner.
  bool addProduct(MarketStore store, MarketProduct product, {int qty = 1}) {
    if (!product.isInStock) return false;
    if (_activeStore != null && _activeStore!.id != store.id && _items.isNotEmpty) {
      _items.clear();
    }
    _activeStore = store;

    final existing = _items[product.id];
    final nextQty = (existing?.quantity ?? 0) + qty;
    if (!product.unlimitedStock && nextQty > product.stockCount) {
      return false;
    }

    if (existing != null) {
      existing.quantity = nextQty;
    } else {
      _items[product.id] = MarketCartItem(product: product, quantity: nextQty);
    }
    notifyListeners();
    return true;
  }

  bool increment(String productId) {
    final item = _items[productId];
    if (item == null) return false;
    if (!item.product.unlimitedStock && item.quantity >= item.product.stockCount) {
      return false;
    }
    item.quantity++;
    notifyListeners();
    return true;
  }

  void decrement(String productId) {
    final item = _items[productId];
    if (item == null) return;
    if (item.quantity > 1) {
      item.quantity--;
    } else {
      _items.remove(productId);
      if (_items.isEmpty) _activeStore = null;
    }
    notifyListeners();
  }

  void remove(String productId) {
    _items.remove(productId);
    if (_items.isEmpty) _activeStore = null;
    notifyListeners();
  }

  void clear() {
    _items.clear();
    _activeStore = null;
    notifyListeners();
  }
}
