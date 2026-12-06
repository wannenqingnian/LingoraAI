import 'package:flutter/material.dart' hide InputDecoration, Text, Tooltip;

import 'package:app_core/app_core.dart';
import 'package:design_system/design_system.dart';
import 'package:localization/localization.dart';

class TranslationStylePage extends StatefulWidget {
  const TranslationStylePage({
    required this.initial,
    required this.onSave,
    super.key,
  });

  final TranslationPreferences initial;
  final Future<void> Function(TranslationPreferences) onSave;

  @override
  State<TranslationStylePage> createState() => _TranslationStylePageState();
}

class _DomainPreset {
  const _DomainPreset({
    required this.category,
    required this.label,
    required this.value,
    this.keywords = const [],
  });

  final String category;
  final String label;
  final String value;
  final List<String> keywords;

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    if (label.toLowerCase().contains(q) ||
        category.toLowerCase().contains(q) ||
        value.toLowerCase().contains(q)) {
      return true;
    }
    return keywords.any((k) => k.toLowerCase().contains(q));
  }
}

const _domainPresets = <_DomainPreset>[
  // 工程与制造
  _DomainPreset(
    category: '工程与制造',
    label: '工业自动化',
    value: '工业自动化与控制工程 (Industrial Automation, PLC & Robotics)',
    keywords: ['plc', '伺服', '工控', '机器人', '传感器', '控制', '偏摆', '产线', 'scada', 'automation'],
  ),
  _DomainPreset(
    category: '工程与制造',
    label: '机械制造',
    value: '机械工程与制造 (Mechanical Engineering & Manufacturing)',
    keywords: ['cnc', '加工', '模具', '公差', 'cad', '机械', '轴承', '液压', 'mechanical'],
  ),
  _DomainPreset(
    category: '工程与制造',
    label: '电子与半导体',
    value: '电子工程与半导体 (Electronics, IC & Semiconductors)',
    keywords: ['芯片', 'pcb', 'ic', '晶圆', '光刻', '电路', '嵌入式', 'fpga', 'mcu', 'semiconductor'],
  ),
  _DomainPreset(
    category: '工程与制造',
    label: '汽车与新能源',
    value: '汽车工程与新能源汽车 (Automotive, EV & Autonomous Driving)',
    keywords: ['车', '智驾', '电池', '电驱', '底盘', 'bms', 'adas', 'automotive', 'ev'],
  ),
  _DomainPreset(
    category: '工程与制造',
    label: '航空航天',
    value: '航空航天工程 (Aerospace & Aviation Engineering)',
    keywords: ['飞机', '卫星', '火箭', '航电', '气动', '飞控', 'aerospace', 'aviation'],
  ),
  _DomainPreset(
    category: '工程与制造',
    label: '能源与电力',
    value: '能源与电力工程 (Energy, Power Systems & Renewables)',
    keywords: ['电网', '光伏', '风电', '储能', '变电', '核电', 'power', 'grid'],
  ),
  _DomainPreset(
    category: '工程与制造',
    label: '化工与材料',
    value: '化学工程与材料科学 (Chemical Engineering & Materials Science)',
    keywords: ['高分子', '合金', '陶瓷', '复合材料', '催化', '化工', 'materials', 'chemistry'],
  ),
  _DomainPreset(
    category: '工程与制造',
    label: '土木与建筑',
    value: '土木工程与建筑设计 (Civil Engineering & Architecture)',
    keywords: ['结构', '施工', 'bim', '桥梁', '暖通', '建筑', 'architecture', 'civil'],
  ),

  // 医学与生命科学
  _DomainPreset(
    category: '医学与生命科学',
    label: '临床医学',
    value: '临床医学与医疗健康 (Clinical Medicine & Healthcare)',
    keywords: ['医院', '诊断', '病理', '外科', '内科', '影像', '医学', 'medical', 'clinical'],
  ),
  _DomainPreset(
    category: '医学与生命科学',
    label: '医学生物',
    value: '医学与生命科学 (Medicine, Biology & Life Sciences)',
    keywords: ['基因', '细胞', '蛋白', '分子', '生物', 'dna', 'rna', 'pcr', 'biology'],
  ),
  _DomainPreset(
    category: '医学与生命科学',
    label: '药学与制药',
    value: '药学与生物制药 (Pharmacology & Biopharmaceuticals)',
    keywords: ['药物', '临床试验', '制剂', 'gmp', 'fda', '药理', 'pharma'],
  ),
  _DomainPreset(
    category: '医学与生命科学',
    label: '医疗器械',
    value: '医疗器械与体外诊断 (Medical Devices & IVD)',
    keywords: ['器械', 'ivd', '监护', '超声', 'ct', 'mri', 'ce', 'iso13485'],
  ),

  // 信息技术与互联网
  _DomainPreset(
    category: '信息技术与互联网',
    label: '软件与计算机',
    value: '计算机与软件工程 (Computer Science & Software Engineering)',
    keywords: ['代码', '编程', '后端', '前端', '架构', 'api', '数据库', 'it', 'software'],
  ),
  _DomainPreset(
    category: '信息技术与互联网',
    label: '人工智能',
    value: '人工智能与机器学习 (Artificial Intelligence & Machine Learning)',
    keywords: ['ai', '大模型', 'llm', '深度学习', '算法', '视觉', 'nlp', 'ml'],
  ),
  _DomainPreset(
    category: '信息技术与互联网',
    label: '网络安全',
    value: '网络安全与信息安全 (Cybersecurity & Network Engineering)',
    keywords: ['安全', '加密', '渗透', '防火墙', '漏洞', '协议', 'security', 'network'],
  ),
  _DomainPreset(
    category: '信息技术与互联网',
    label: '通信与物联网',
    value: '通信工程与物联网 (Telecommunications, 5G & IoT)',
    keywords: ['5g', '射频', '天线', '蓝牙', 'wifi', 'iot', '基站', 'telecom'],
  ),
  _DomainPreset(
    category: '信息技术与互联网',
    label: '游戏本地化',
    value: '游戏开发与本地化 (Video Games & Localization)',
    keywords: ['游戏', 'rpg', '剧情', '道具', '技能', '电竞', 'game'],
  ),

  // 商科、法律与金融
  _DomainPreset(
    category: '商科、法律与金融',
    label: '法律与合同',
    value: '法律与合同合规 (Legal, Contracts & Compliance)',
    keywords: ['合同', '条款', '诉讼', '仲裁', '法规', '隐私', 'gdpr', 'legal'],
  ),
  _DomainPreset(
    category: '商科、法律与金融',
    label: '知识产权与专利',
    value: '知识产权与专利文献 (Intellectual Property & Patents)',
    keywords: ['专利', '权利要求', '商标', '版权', '说明书', 'patent', 'ip'],
  ),
  _DomainPreset(
    category: '商科、法律与金融',
    label: '金融财经',
    value: '金融、投资与经济学 (Finance, Investment & Economics)',
    keywords: ['证券', '基金', '银行', '宏观', '衍生品', '估值', 'finance'],
  ),
  _DomainPreset(
    category: '商科、法律与金融',
    label: '会计与审计',
    value: '会计、财务与审计 (Accounting, Finance & Auditing)',
    keywords: ['财报', '税务', '资产负债', '现金流', 'ifrs', 'gaap', 'audit'],
  ),
  _DomainPreset(
    category: '商科、法律与金融',
    label: '外贸与物流',
    value: '国际贸易与供应链物流 (International Trade & Supply Chain)',
    keywords: ['报关', '提单', '信用证', '海运', '空运', '仓储', 'incoterms', 'logistics'],
  ),
  _DomainPreset(
    category: '商科、法律与金融',
    label: '电商与营销',
    value: '跨境电商与市场营销 (E-commerce & Marketing)',
    keywords: ['运营', '广告', '品牌', '详情页', '转化', '社媒', 'marketing'],
  ),

  // 科研、教育与人文
  _DomainPreset(
    category: '科研、教育与人文',
    label: '物理与数学',
    value: '物理学与数学 (Physics & Mathematics)',
    keywords: ['量子', '光学', '力学', '微积分', '拓扑', '统计', 'physics', 'math'],
  ),
  _DomainPreset(
    category: '科研、教育与人文',
    label: '环境与农林',
    value: '环境科学、气象与农林 (Environmental Science & Agriculture)',
    keywords: ['环保', '碳中和', '生态', '地质', '农业', '气象', 'environment'],
  ),
  _DomainPreset(
    category: '科研、教育与人文',
    label: '教育与学术',
    value: '高等教育与学术论文 (Academic Research & Education)',
    keywords: ['论文', '期刊', '摘要', '综述', '实验', '课程', 'academic'],
  ),
  _DomainPreset(
    category: '科研、教育与人文',
    label: '影视与文学',
    value: '影视字幕与文学出版 (Film Subtitles, Media & Literature)',
    keywords: ['电影', '字幕', '小说', '动漫', '剧本', '出版', 'literature'],
  ),
  _DomainPreset(
    category: '科研、教育与人文',
    label: '旅游与餐饮',
    value: '旅游、酒店与美食餐饮 (Travel, Hospitality & Culinary)',
    keywords: ['菜单', '酒店', '景点', '航空', '美食', '旅行', 'travel'],
  ),
];

String _displayDomainLabel(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '通用（不限领域）';
  for (final preset in _domainPresets) {
    if (preset.value == trimmed || preset.label == trimmed) {
      return '${preset.label} · ${preset.category}';
    }
  }
  return trimmed;
}

class _TranslationStylePageState extends State<TranslationStylePage> {
  late var _preferences = widget.initial;
  late final _custom = TextEditingController(
    text: widget.initial.customInstruction,
  );
  late final _tone = TextEditingController(text: widget.initial.tone);
  late final _region = TextEditingController(text: widget.initial.region);
  late final _honorifics = TextEditingController(
    text: widget.initial.honorifics,
  );
  late final _domain = TextEditingController(text: widget.initial.domain);
  late final _audience = TextEditingController(text: widget.initial.audience);
  late final _habits = TextEditingController(
    text: widget.initial.writingHabits,
  );
  late final _banned = TextEditingController(text: widget.initial.bannedTerms);
  late final _fixed = TextEditingController(
    text: widget.initial.fixedTranslations,
  );
  late final _domainSearch = TextEditingController();
  late bool _showAdvanced =
      widget.initial.tone.trim().isNotEmpty ||
      widget.initial.region.trim().isNotEmpty ||
      widget.initial.honorifics.trim().isNotEmpty ||
      widget.initial.audience.trim().isNotEmpty ||
      widget.initial.writingHabits.trim().isNotEmpty ||
      widget.initial.bannedTerms.trim().isNotEmpty ||
      widget.initial.fixedTranslations.trim().isNotEmpty;
  var _saving = false;
  String? _error;

  bool get _isCurrentlyDefault =>
      _preferences.style == TranslationStyle.natural &&
      _custom.text.trim().isEmpty &&
      _tone.text.trim().isEmpty &&
      _region.text.trim().isEmpty &&
      _honorifics.text.trim().isEmpty &&
      _domain.text.trim().isEmpty &&
      _audience.text.trim().isEmpty &&
      _habits.text.trim().isEmpty &&
      _banned.text.trim().isEmpty &&
      _fixed.text.trim().isEmpty;

  void _resetToDefault() {
    setState(() {
      _preferences = const TranslationPreferences();
      _custom.clear();
      _tone.clear();
      _region.clear();
      _honorifics.clear();
      _domain.clear();
      _domainSearch.clear();
      _audience.clear();
      _habits.clear();
      _banned.clear();
      _fixed.clear();
      _error = null;
    });
  }

  @override
  void dispose() {
    for (final controller in [
      _custom,
      _tone,
      _region,
      _honorifics,
      _domain,
      _domainSearch,
      _audience,
      _habits,
      _banned,
      _fixed,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final preferences = TranslationPreferences(
      style: _preferences.style,
      tone: _tone.text,
      region: _region.text,
      honorifics: _honorifics.text,
      domain: _domain.text,
      audience: _audience.text,
      writingHabits: _habits.text,
      bannedTerms: _banned.text,
      fixedTranslations: _fixed.text,
      customInstruction: _custom.text,
    );
    if (preferences.style == TranslationStyle.custom &&
        preferences.customInstruction.trim().isEmpty) {
      setState(() => _error = '请填写自定义风格说明。');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(preferences);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) setState(() => _error = '无法保存翻译偏好。');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final currentDomain = _domain.text.trim();
    final domainQuery = _domainSearch.text.trim();
    final matchedDomains = [
      for (final preset in _domainPresets)
        if (preset.matches(domainQuery)) preset,
    ];
    final groupedDomains = <String, List<_DomainPreset>>{};
    for (final preset in matchedDomains) {
      groupedDomains.putIfAbsent(preset.category, () => []).add(preset);
    }
    final exactDomainMatch =
        domainQuery.isNotEmpty &&
        _domainPresets.any(
          (p) =>
              p.label.toLowerCase() == domainQuery.toLowerCase() ||
              p.value.toLowerCase() == domainQuery.toLowerCase(),
        );

    return LingoraBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('翻译风格'),
          actions: [
            TextButton(
              onPressed: _saving || _isCurrentlyDefault
                  ? null
                  : _resetToDefault,
              child: const Text('恢复默认'),
            ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                children: [
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                      children: [
                  Text('选择风格', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final style in TranslationStyle.values)
                        ChoiceChip(
                          avatar: style == TranslationStyle.custom
                              ? const Icon(Icons.add, size: 16)
                              : null,
                          label: Text(style.label),
                          selected: _preferences.style == style,
                          onSelected: _saving
                              ? null
                              : (_) => setState(() {
                                  _preferences = _preferences.copyWith(
                                    style: style,
                                  );
                                  _error = null;
                                }),
                        ),
                    ],
                  ),
                  if (_preferences.style == TranslationStyle.custom) ...[
                    const SizedBox(height: 16),
                    Text(
                      '自定义风格说明',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _custom,
                      minLines: 2,
                      maxLines: 5,
                      decoration: InputDecoration(
                        hintText: '例如：保持技术手册风格，术语准确、句式简明',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ],
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      Text('专业领域', style: theme.textTheme.titleMedium),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _displayDomainLabel(currentDomain),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: currentDomain.isEmpty
                                ? colors.onSurfaceVariant
                                : colors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '可与任意风格自由组合（如「智能自然」+「工业自动化」），日常句保持自然，专业词按行业译法处理。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _domainSearch,
                    decoration: InputDecoration(
                      hintText: '搜索专业领域或关键词（如：自动化、PLC、医学、专利、芯片）',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: domainQuery.isEmpty
                          ? null
                          : IconButton(
                              onPressed: () => setState(_domainSearch.clear),
                              icon: const Icon(Icons.close),
                            ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 12),
                  if (domainQuery.isEmpty) ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('通用（不限领域）'),
                          selected: currentDomain.isEmpty,
                          onSelected: _saving
                              ? null
                              : (_) => setState(_domain.clear),
                        ),
                      ],
                    ),
                  ],
                  for (final entry in groupedDomains.entries) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 12, bottom: 8),
                      child: Text(
                        entry.key,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final preset in entry.value)
                          ChoiceChip(
                            label: Text(preset.label),
                            selected: currentDomain == preset.value,
                            onSelected: _saving
                                ? null
                                : (_) => setState(
                                    () => _domain.text = preset.value,
                                  ),
                          ),
                      ],
                    ),
                  ],
                  if (domainQuery.isNotEmpty && !exactDomainMatch) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ActionChip(
                          avatar: const Icon(Icons.add, size: 16),
                          label: Text('使用自定义领域：「$domainQuery」'),
                          onPressed: _saving
                              ? null
                              : () => setState(() {
                                  _domain.text = domainQuery;
                                  _domainSearch.clear();
                                }),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 20),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: ExpansionTile(
                      initiallyExpanded: _showAdvanced,
                      onExpansionChanged: (expanded) =>
                          setState(() => _showAdvanced = expanded),
                      shape: const Border(),
                      collapsedShape: const Border(),
                      title: const Text('更多个性化偏好（可选）'),
                      subtitle: const Text('语气、地区用语、敬语、受众与固定译法'),
                      childrenPadding: const EdgeInsets.fromLTRB(
                        16,
                        4,
                        16,
                        16,
                      ),
                      children: [
                        _field(_tone, '表达语气', '例如：温和、直接、幽默'),
                        _field(_region, '地区用语', '例如：中国大陆、英国英语'),
                        _field(_honorifics, '敬语等级', '例如：正式敬语、亲近自然'),
                        _field(_audience, '目标受众', '例如：普通读者、技术人员'),
                        _field(_habits, '表达习惯', '例如：短句、主动语态'),
                        _field(_banned, '禁用词汇', '用逗号分隔需要避免的词'),
                        _field(_fixed, '固定译法', '例如：Orbit → 轨道'),
                      ],
                    ),
                  ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_error case final error?)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Text(
                              error,
                              style: TextStyle(color: colors.error),
                            ),
                          ),
                        SizedBox(
                          height: 50,
                          child: FilledButton.icon(
                            onPressed: _saving ? null : _save,
                            icon: const Icon(Icons.save_outlined),
                            label: Text(_saving ? '正在保存' : '保存偏好'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _field(TextEditingController controller, String label, String hint) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 6),
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            TextField(
              controller: controller,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(hintText: hint),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      );
}
