import '../../domain/models/models.dart';
import 'seed_palette.dart';

List<Category> seedCategories() {
  return const [
    Category(
      id: 'cat_stock',
      name: '炒股',
      colorValue: SeedPalette.redValue,
      iconKey: 'trending-up',
      sortOrder: 0,
    ),
    Category(
      id: 'cat_stock_position',
      name: '持仓',
      colorValue: SeedPalette.redValue,
      iconKey: 'wallet',
      parentId: 'cat_stock',
      sortOrder: 0,
    ),
    Category(
      id: 'cat_stock_plan',
      name: '交易计划',
      colorValue: SeedPalette.orangeValue,
      iconKey: 'pen-tool',
      parentId: 'cat_stock',
      sortOrder: 1,
    ),
    Category(
      id: 'cat_archive',
      name: '档案馆',
      colorValue: SeedPalette.cyanValue,
      iconKey: 'archive',
      sortOrder: 1,
    ),
    Category(
      id: 'cat_archive_in',
      name: '接收登记',
      colorValue: SeedPalette.cyanValue,
      iconKey: 'book-open',
      parentId: 'cat_archive',
      sortOrder: 0,
    ),
    Category(
      id: 'cat_archive_lend',
      name: '借阅',
      colorValue: SeedPalette.brandValue,
      iconKey: 'users',
      parentId: 'cat_archive',
      sortOrder: 1,
    ),
    Category(
      id: 'cat_family',
      name: '家庭',
      colorValue: SeedPalette.greenValue,
      iconKey: 'home',
      sortOrder: 2,
    ),
    Category(
      id: 'cat_work',
      name: '工作',
      colorValue: SeedPalette.brandValue,
      iconKey: 'briefcase',
      sortOrder: 3,
    ),
    Category(
      id: 'cat_gym',
      name: '健身房打卡',
      colorValue: SeedPalette.pinkValue,
      iconKey: 'dumbbell',
      sortOrder: 4,
      archived: true,
    ),
    Category(
      id: 'cat_travel',
      name: '旅行清单',
      colorValue: SeedPalette.purpleValue,
      iconKey: 'plane',
      sortOrder: 5,
      archived: true,
    ),
  ];
}
