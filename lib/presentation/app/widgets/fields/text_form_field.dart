import 'package:casa_empenio_pe/presentation/app/assets/assets.dart';
import 'package:casa_empenio_pe/presentation/app/utils/monto_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _iconSize = 24.0;

class AppTextFormField extends StatefulWidget {
  const AppTextFormField({
    Key? key,
    this.onChanged,
    required this.labelText,
    this.obscureText = false,
    this.controller,
    this.maxLength,
    this.keyboardType = TextInputType.text,
    this.initialValue,
    this.validator,
    this.isValid,
    this.inputFormatters,
    this.inputStyle,
    this.preffixIcon,
    this.preffix,
    this.suffix,
    this.suffixIcon,
    this.enabled = true,
    this.textDirection = TextDirection.ltr,
    this.esMonto = false,
  }) : super(key: key);
  final void Function(String)? onChanged;
  final String labelText;
  final bool obscureText;
  final TextEditingController? controller;
  final int? maxLength;
  final TextInputType? keyboardType;
  final String? initialValue;
  final FormFieldValidator<String>? validator;
  final ValueChanged<bool>? isValid;
  final List<TextInputFormatter>? inputFormatters;
  final TextStyle? inputStyle;
  final Widget? suffixIcon;
  final Widget? preffixIcon;
  final Widget? preffix;
  final Widget? suffix;
  final bool? enabled;
  final TextDirection textDirection;

  /// Campo de dinero: "20.000" se lee como 20000 y, mientras se escribe, se muestra cómo se registrará (en números y en letras).
  final bool esMonto;

  @override
  State<AppTextFormField> createState() => _AppTextFormFieldState();
}

class _AppTextFormFieldState extends State<AppTextFormField> {
  late FocusNode _focusNode;
  bool _hasError = false;
  String _texto = '';

  void _alCambiarControlador() {
    if (!mounted) return;
    final t = widget.controller?.text ?? '';
    if (t != _texto) setState(() => _texto = t);
  }

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode();
    _focusNode.addListener(focusListener);
    _texto = widget.controller?.text ?? widget.initialValue ?? '';
    if (widget.esMonto) widget.controller?.addListener(_alCambiarControlador);
  }

  @override
  void dispose() {
    if (widget.esMonto) widget.controller?.removeListener(_alCambiarControlador);
    _focusNode
      ..removeListener(focusListener)
      ..dispose();
    super.dispose();
  }

  void focusListener() {
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      textDirection: widget.textDirection,
      enabled: widget.enabled,
      initialValue: widget.initialValue,
      controller: widget.controller,
      onChanged: (v) {
        if (widget.esMonto && widget.controller == null) setState(() => _texto = v);
        widget.onChanged?.call(v);
      },
      inputFormatters: widget.esMonto
          ? <TextInputFormatter>[...?widget.inputFormatters, const MontoFormatter()]
          : widget.inputFormatters,
      focusNode: _focusNode,
      obscureText: widget.obscureText,
      maxLength: widget.maxLength,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      keyboardType: widget.keyboardType,
      decoration: InputDecoration(
        prefix: widget.preffix != null
            ? Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: widget.preffix,
              )
            : null,
        prefixIcon: widget.preffixIcon != null
            ? Center(
                child: widget.preffixIcon,
              )
            : null,
        suffix: widget.suffix != null
            ? Padding(
                padding: const EdgeInsets.only(right: 10),
                child: widget.suffix,
              )
            : null,
        suffixIcon: widget.suffixIcon != null
            ? Center(
                child: widget.suffixIcon,
              )
            : null,
        labelText: widget.labelText,
        helperText: widget.esMonto ? vistaPreviaMonto(_texto) : null,
        helperMaxLines: 3,
        helperStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
        counterText: '',
        suffixIconConstraints: const BoxConstraints(
          maxWidth: _iconSize + 30,
        ),
        prefixIconConstraints: const BoxConstraints(
          maxWidth: _iconSize + 30,
        ),
        disabledBorder: const OutlineInputBorder(
          borderSide: BorderSide(color: AppColors.secondaryText),
        ),
        labelStyle: TextStyle(
          fontWeight: FontWeight.w400,
          fontSize: 14,
          color: _focusNode.hasFocus
              ? _hasError
                  ? AppColors.error
                  : AppColors.buttonPrimary
              : _hasError
                  ? AppColors.error
                  : AppColors.secondaryText,
        ),
      ),
      validator: (value) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final result = widget.validator?.call(value);
          if (mounted) {
            setState(() {
              _hasError = result != null;
            });
            widget.isValid?.call(result == null);
          }
        });
        return widget.validator?.call(value);
      },
      autocorrect: false,
      enableSuggestions: false,
      obscuringCharacter: '*',
      textCapitalization: widget.keyboardType == TextInputType.emailAddress
          ? TextCapitalization.none
          : TextCapitalization.sentences,
      style: widget.inputStyle ??
          const TextStyle(
            color: AppColors.secondaryText,
            fontWeight: FontWeight.w400,
            fontSize: 14,
          ),
    );
  }
}
