import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../data/services/image_saver.dart';
import '../user_error_message.dart';
import '../layout/adaptive_presentation.dart';

typedef ImageBytesLoader = Future<Uint8List> Function(
  String url, {
  required bool forceRefresh,
});

class FullscreenImagePage extends StatefulWidget {
  FullscreenImagePage({
    super.key,
    String? url,
    List<String>? urls,
    this.initialIndex = 0,
    this.imageBytesLoader,
  }) : urls = urls ?? (url == null ? const <String>[] : <String>[url]);

  final List<String> urls;
  final int initialIndex;
  final ImageBytesLoader? imageBytesLoader;

  @override
  State<FullscreenImagePage> createState() => _FullscreenImagePageState();
}

class _FullscreenImagePageState extends State<FullscreenImagePage> {
  late final PageController _pageController;
  late int _index;
  bool _currentPageZoomed = false;

  @override
  void initState() {
    super.initState();
    _index = _clampIndex(widget.initialIndex);
    _pageController = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final urls = widget.urls;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: urls.isEmpty
                ? const Center(
                    child: Text(
                      '图片加载失败',
                      style: TextStyle(color: Color(0xFFBDBDBD)),
                    ),
                  )
                : GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => Navigator.of(context).pop(),
                    onLongPress: _showImageActions,
                    child: PageView.builder(
                      controller: _pageController,
                      physics: _currentPageZoomed
                          ? const NeverScrollableScrollPhysics()
                          : const PageScrollPhysics(),
                      itemCount: urls.length,
                      onPageChanged: (value) {
                        setState(() {
                          _index = value;
                          _currentPageZoomed = false;
                        });
                      },
                      itemBuilder: (context, index) {
                        return _ZoomableImage(
                          key: ValueKey(urls[index]),
                          url: urls[index],
                          imageBytesLoader: widget.imageBytesLoader,
                          onSwipePrevious: _previousPage,
                          onSwipeNext: _nextPage,
                          onZoomChanged: (zoomed) {
                            if (_index != index ||
                                _currentPageZoomed == zoomed) {
                              return;
                            }
                            setState(() => _currentPageZoomed = zoomed);
                          },
                        );
                      },
                    ),
                  ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.only(top: 4, right: 6),
                child: IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close, color: Colors.white, size: 30),
                  tooltip: '关闭',
                ),
              ),
            ),
          ),
          if (urls.length > 1)
            SafeArea(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.42),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      child: Text(
                        '${_index + 1} / ${urls.length}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _showImageActions() async {
    final urls = widget.urls;
    if (urls.isEmpty) {
      return;
    }
    const sheetBackground = Color(0xFF111111);
    const actionForeground = Color(0xFFF2F2F2);
    final action = await showShuYoActionSheet<_ImageAction>(
      context: context,
      backgroundColor: sheetBackground,
      builder: (context) {
        final isForm = ShuYoSheetPresentation.isFormSheetOf(context);
        return ShuYoSheetSurface(
          backgroundColor: Colors.transparent,
          topPadding: isForm ? 12 : 4,
          bottomPadding: 14,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!isForm)
                Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(top: 6, bottom: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF7A7A7A),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ListTile(
                iconColor: actionForeground,
                textColor: actionForeground,
                leading: const Icon(Icons.download_outlined),
                title: Text(urls.length > 1 ? '保存当前图片' : '保存图片'),
                onTap: () {
                  Navigator.of(context).pop(_ImageAction.saveCurrent);
                },
              ),
              if (urls.length > 1)
                ListTile(
                  iconColor: actionForeground,
                  textColor: actionForeground,
                  leading: const Icon(Icons.collections_outlined),
                  title: Text('保存全部图片（${urls.length}）'),
                  onTap: () {
                    Navigator.of(context).pop(_ImageAction.saveAll);
                  },
                ),
            ],
          ),
        );
      },
    );
    if (!mounted) return;
    if (action == _ImageAction.saveCurrent) {
      await _saveImage(urls[_index]);
    } else if (action == _ImageAction.saveAll) {
      await _saveAllImages(urls);
    }
  }

  Future<void> _saveImage(String url) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('正在保存图片…')));
    try {
      await _save(url);
      if (!mounted) {
        return;
      }
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('图片已保存到相册')));
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(
            UserErrorMessage.format(error, fallback: '图片保存失败，请稍后重试'),
          ),
        ));
    }
  }

  Future<void> _saveAllImages(List<String> urls) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('正在保存 ${urls.length} 张图片…')));
    var saved = 0;
    for (final url in urls) {
      try {
        await _save(url);
        saved++;
      } on Object {
        // 保存多图时不中断后续图片，最终给出汇总结果。
      }
    }
    if (!mounted) {
      return;
    }
    final failed = urls.length - saved;
    final message =
        failed == 0 ? '已保存 $saved 张图片' : '已保存 $saved 张图片，$failed 张保存失败';
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _save(String url) async {
    final loader = widget.imageBytesLoader;
    if (loader == null) {
      await ImageSaver.saveNetworkImage(url);
    } else {
      final bytes = await loader(url, forceRefresh: false);
      await ImageSaver.saveImageBytes(url, bytes);
    }
  }

  void _previousPage() => _animateToPage(_index - 1);

  void _nextPage() => _animateToPage(_index + 1);

  void _animateToPage(int index) {
    if (index < 0 || index >= widget.urls.length) {
      return;
    }
    setState(() => _currentPageZoomed = false);
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  int _clampIndex(int value) {
    if (widget.urls.isEmpty || value < 0) {
      return 0;
    }
    final maxIndex = widget.urls.length - 1;
    return value > maxIndex ? maxIndex : value;
  }
}

enum _ImageAction { saveCurrent, saveAll }

class _ImageLoadError extends StatelessWidget {
  const _ImageLoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.broken_image_outlined,
            color: Color(0xFFBDBDBD),
            size: 36,
          ),
          const SizedBox(height: 10),
          const Text(
            '图片加载失败',
            style: TextStyle(color: Color(0xFFBDBDBD)),
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('重试'),
            style: TextButton.styleFrom(foregroundColor: Colors.white),
          ),
        ],
      ),
    );
  }
}

class _ZoomableImage extends StatefulWidget {
  const _ZoomableImage({
    super.key,
    required this.url,
    this.imageBytesLoader,
    required this.onZoomChanged,
    required this.onSwipePrevious,
    required this.onSwipeNext,
  });

  final String url;
  final ImageBytesLoader? imageBytesLoader;
  final ValueChanged<bool> onZoomChanged;
  final VoidCallback onSwipePrevious;
  final VoidCallback onSwipeNext;

  @override
  State<_ZoomableImage> createState() => _ZoomableImageState();
}

class _ZoomableImageState extends State<_ZoomableImage> {
  static const _pageSwipeThreshold = 72.0;
  static const _edgeTolerance = 2.0;
  static const _longImageViewportMultiplier = 1.22;

  final _controller = TransformationController();
  late final ImageStreamListener _imageListener;
  ImageStream? _imageStream;
  ImageProvider? _imageProvider;
  Size? _imageSize;
  Size? _viewportSize;
  int _reloadToken = 0;
  bool _sourceReady = false;
  bool _imageLoadFailed = false;
  bool _zoomed = false;
  bool _clamping = false;
  bool _pageSwipeTriggered = false;
  double _horizontalDrag = 0;

  @override
  void initState() {
    super.initState();
    _imageListener = ImageStreamListener((info, _) {
      _imageSize = Size(
        info.image.width.toDouble(),
        info.image.height.toDouble(),
      );
      _imageLoadFailed = false;
      _setZoomed(_shouldPanAtRest);
      _clampTransform();
    }, onError: (error, stackTrace) {
      _imageSize = null;
      _imageLoadFailed = true;
      _setZoomed(false);
      if (mounted) {
        setState(() {});
      }
    });
    _controller.addListener(_handleTransformChanged);
    _loadImage();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_sourceReady) {
      _resolveImage();
    }
  }

  @override
  void didUpdateWidget(covariant _ZoomableImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.imageBytesLoader != widget.imageBytesLoader) {
      _reloadToken++;
      _imageStream?.removeListener(_imageListener);
      _imageStream = null;
      _imageProvider = null;
      _imageSize = null;
      _sourceReady = false;
      _imageLoadFailed = false;
      _controller.value = Matrix4.identity();
      _setZoomed(false);
      _loadImage();
    }
  }

  @override
  void dispose() {
    _imageStream?.removeListener(_imageListener);
    _controller
      ..removeListener(_handleTransformChanged)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _viewportSize = Size(constraints.maxWidth, constraints.maxHeight);
        if (!_sourceReady) {
          return const Center(
            child: CircularProgressIndicator(strokeWidth: 3),
          );
        }
        if (_imageLoadFailed) {
          return _ImageLoadError(onRetry: _retry);
        }
        final longImageSize = _longImageDisplaySize;
        final isLongImage = longImageSize != null;
        return InteractiveViewer(
          transformationController: _controller,
          constrained: !isLongImage,
          minScale: 1,
          maxScale: 5,
          panEnabled: _zoomed || isLongImage,
          scaleEnabled: true,
          boundaryMargin: EdgeInsets.zero,
          onInteractionStart: (_) {
            _horizontalDrag = 0;
            _pageSwipeTriggered = false;
          },
          onInteractionUpdate: _handleInteractionUpdate,
          onInteractionEnd: (_) {
            _horizontalDrag = 0;
            _pageSwipeTriggered = false;
            _resetIfNeeded();
          },
          child: isLongImage
              ? SizedBox(
                  width: longImageSize.width,
                  height: longImageSize.height,
                  child: _buildImage(
                    width: longImageSize.width,
                    height: longImageSize.height,
                    fit: BoxFit.contain,
                  ),
                )
              : SizedBox.expand(
                  child: Center(
                    child: _buildImage(
                      width: double.infinity,
                      height: double.infinity,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
        );
      },
    );
  }

  Widget _buildImage({
    required double width,
    required double height,
    required BoxFit fit,
  }) {
    return Image(
      image: _imageProvider!,
      key: ValueKey('${widget.url}:$_reloadToken'),
      width: width,
      height: height,
      fit: fit,
      errorBuilder: (context, error, stackTrace) =>
          _ImageLoadError(onRetry: _retry),
    );
  }

  void _resolveImage() {
    final provider = _imageProvider;
    if (!_sourceReady || provider == null) {
      return;
    }
    final oldStream = _imageStream;
    final newStream = provider.resolve(
      createLocalImageConfiguration(context),
    );
    if (oldStream?.key == newStream.key) {
      return;
    }
    oldStream?.removeListener(_imageListener);
    _imageStream = newStream..addListener(_imageListener);
  }

  Future<void> _loadImage({bool forceRefresh = false}) async {
    final token = _reloadToken;
    final loader = widget.imageBytesLoader;
    final ImageProvider provider;
    try {
      if (loader == null) {
        provider = NetworkImage(widget.url);
      } else {
        provider = MemoryImage(
          await loader(widget.url, forceRefresh: forceRefresh),
        );
      }
    } on Object {
      if (!mounted || token != _reloadToken) return;
      setState(() {
        _sourceReady = true;
        _imageLoadFailed = true;
      });
      return;
    }
    if (!mounted || token != _reloadToken) return;
    setState(() {
      _imageProvider = provider;
      _sourceReady = true;
    });
    // The initial call happens in initState, before inherited MediaQuery data
    // may be read. didChangeDependencies resolves the first image; a deferred
    // resolve also covers retries and URL changes after that lifecycle step.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _resolveImage();
    });
  }

  Future<void> _retry() async {
    final provider = _imageProvider;
    final token = ++_reloadToken;
    _imageStream?.removeListener(_imageListener);
    _imageStream = null;
    _imageProvider = null;
    _imageSize = null;
    _sourceReady = false;
    _imageLoadFailed = false;
    _zoomed = false;
    _controller.value = Matrix4.identity();
    widget.onZoomChanged(false);
    setState(() {});
    await provider?.evict();
    if (!mounted || token != _reloadToken) return;
    await _loadImage(forceRefresh: true);
  }

  void _handleInteractionUpdate(ScaleUpdateDetails details) {
    if (!_zoomed || details.pointerCount > 1 || _pageSwipeTriggered) {
      return;
    }
    final delta = details.focalPointDelta;
    if (delta.dx.abs() <= delta.dy.abs()) {
      return;
    }
    _horizontalDrag += delta.dx;
    if (_horizontalDrag > _pageSwipeThreshold && _isAtLeftEdge) {
      _pageSwipeTriggered = true;
      widget.onSwipePrevious();
    } else if (_horizontalDrag < -_pageSwipeThreshold && _isAtRightEdge) {
      _pageSwipeTriggered = true;
      widget.onSwipeNext();
    }
  }

  void _handleTransformChanged() {
    if (_clamping) {
      return;
    }
    final scale = _controller.value.getMaxScaleOnAxis();
    if (scale <= 1.01) {
      _setZoomed(_shouldPanAtRest);
      if (_shouldPanAtRest) {
        _clampTransform();
      }
      return;
    }
    _setZoomed(true);
    _clampTransform();
  }

  void _resetIfNeeded() {
    if (_controller.value.getMaxScaleOnAxis() <= 1.01) {
      if (_shouldPanAtRest) {
        _clampTransform();
        _setZoomed(true);
        return;
      }
      _controller.value = Matrix4.identity();
      _setZoomed(false);
      return;
    }
    _clampTransform();
  }

  void _clampTransform() {
    final horizontal = _translationBounds(horizontal: true);
    final vertical = _translationBounds(horizontal: false);
    if (horizontal == null || vertical == null) {
      return;
    }
    final matrix = _controller.value.clone();
    final nextX = matrix.storage[12].clamp(horizontal.min, horizontal.max);
    final nextY = matrix.storage[13].clamp(vertical.min, vertical.max);
    if ((nextX - matrix.storage[12]).abs() < 0.1 &&
        (nextY - matrix.storage[13]).abs() < 0.1) {
      return;
    }
    matrix.storage[12] = nextX.toDouble();
    matrix.storage[13] = nextY.toDouble();
    _clamping = true;
    _controller.value = matrix;
    _clamping = false;
  }

  bool get _isAtLeftEdge {
    final bounds = _translationBounds(horizontal: true);
    if (bounds == null) {
      return true;
    }
    return _controller.value.storage[12] >= bounds.max - _edgeTolerance;
  }

  bool get _isAtRightEdge {
    final bounds = _translationBounds(horizontal: true);
    if (bounds == null) {
      return true;
    }
    return _controller.value.storage[12] <= bounds.min + _edgeTolerance;
  }

  _TranslationBounds? _translationBounds({required bool horizontal}) {
    final viewport = _viewportSize;
    final image = _imageSize;
    if (viewport == null || image == null) {
      return null;
    }
    final fitted = _baseDisplaySize(viewport, image);
    final viewportExtent = horizontal ? viewport.width : viewport.height;
    final fittedExtent = horizontal ? fitted.width : fitted.height;
    final baseOffset =
        fittedExtent > viewportExtent ? 0 : (viewportExtent - fittedExtent) / 2;
    final scale = _controller.value.getMaxScaleOnAxis();
    final scaledExtent = fittedExtent * scale;
    if (scaledExtent <= viewportExtent) {
      final centered = (viewportExtent - scaledExtent) / 2 - baseOffset * scale;
      return _TranslationBounds(centered, centered);
    }
    final min = viewportExtent - (baseOffset + fittedExtent) * scale;
    final max = -baseOffset * scale;
    return _TranslationBounds(min, max);
  }

  bool get _shouldPanAtRest => _longImageDisplaySize != null;

  Size? get _longImageDisplaySize {
    final viewport = _viewportSize;
    final image = _imageSize;
    if (viewport == null ||
        image == null ||
        viewport.width <= 0 ||
        image.width <= 0 ||
        image.height <= 0) {
      return null;
    }
    final height = viewport.width * image.height / image.width;
    if (height <= viewport.height * _longImageViewportMultiplier) {
      return null;
    }
    return Size(viewport.width, height);
  }

  Size _baseDisplaySize(Size viewport, Size image) {
    final longImageSize = _longImageDisplaySize;
    if (longImageSize != null) {
      return longImageSize;
    }
    return _fittedImageSize(viewport, image);
  }

  Size _fittedImageSize(Size viewport, Size image) {
    final imageRatio = image.width / image.height;
    final viewportRatio = viewport.width / viewport.height;
    if (imageRatio > viewportRatio) {
      return Size(viewport.width, viewport.width / imageRatio);
    }
    return Size(viewport.height * imageRatio, viewport.height);
  }

  void _setZoomed(bool value) {
    if (_zoomed == value) {
      return;
    }
    _zoomed = value;
    widget.onZoomChanged(value);
    if (mounted) {
      setState(() {});
    }
  }
}

class _TranslationBounds {
  const _TranslationBounds(this.min, this.max);

  final double min;
  final double max;
}
