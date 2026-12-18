import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';

class PinKeypadField extends StatelessWidget {
  const PinKeypadField({
    super.key,
    required this.controller,
    required this.decoration,
    this.enabled = true,
    this.obscureText = true,
    this.validator,
  });

  final TextEditingController controller;
  final InputDecoration decoration;
  final bool enabled;
  final bool obscureText;
  final FormFieldValidator<String>? validator;

  Future<void> _openKeypad(BuildContext context) async {
    FocusScope.of(context).unfocus();
    await showFourDigitKeypad(
      context,
      title: decoration.labelText ?? 'Enter PIN',
      initialDigits: controller.text,
      onChanged: (value) => controller.text = value,
    );
  }

  static Future<String?> showFourDigitKeypad(
    BuildContext context, {
    required String title,
    String initialDigits = '',
    ValueChanged<String>? onChanged,
  }) {
    var digits = initialDigits.length < 4 ? initialDigits : '';
    const green = tongoGreen;
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppTheme.background,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          void updateDigits(String value) {
            if (digits.length == 4) return;
            setState(() => digits = value);
            onChanged?.call(value);
            if (value.length == 4) Navigator.pop(context, value);
          }

          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 28,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.background,
                      borderRadius: BorderRadius.circular(32),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircleAvatar(
                          radius: 28,
                          backgroundColor: tongoMint,
                          child: Icon(Icons.lock_outline, color: green),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 8),
                        const Text('Enter four digits'),
                        const SizedBox(height: 22),
                        Semantics(
                          label: '${digits.length} of 4 digits entered',
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              for (var i = 0; i < 4; i++)
                                Container(
                                  width: 14,
                                  height: 14,
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(color: green, width: 2),
                                    color: i < digits.length
                                        ? green
                                        : Colors.transparent,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                        for (final row in const ['123', '456', '789', ' 0<'])
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                for (final key in row.split(''))
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                      ),
                                      child: SizedBox(
                                        height: MediaQuery.sizeOf(context).height < 650 ? 48 : 64,
                                        child: key == ' '
                                            ? const SizedBox()
                                            : key == '<'
                                            ? IconButton(
                                                tooltip: 'Delete digit',
                                                onPressed: digits.isEmpty
                                                    ? null
                                                    : () => updateDigits(
                                                        digits.substring(
                                                          0,
                                                          digits.length - 1,
                                                        ),
                                                      ),
                                                icon: const Icon(
                                                  Icons.backspace_outlined,
                                                  color: green,
                                                ),
                                              )
                                            : TextButton(
                                                style: TextButton.styleFrom(
                                                  padding: EdgeInsets.zero,
                                                  shape:
                                                      const RoundedRectangleBorder(
                                                        borderRadius:
                                                            BorderRadius.all(
                                                              Radius.circular(
                                                                6,
                                                              ),
                                                            ),
                                                      ),
                                                  backgroundColor: const Color(
                                                    0xFFE8FAF2,
                                                  ),
                                                  foregroundColor: const Color(
                                                    0xFF092B35,
                                                  ),
                                                ),
                                                onPressed: digits.length == 4
                                                    ? null
                                                    : () => updateDigits(
                                                        digits + key,
                                                      ),
                                                child: Text(
                                                  key,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .titleLarge,
                                                ),
                                              ),
                                      ),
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
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    decoration: decoration.copyWith(
      suffixIcon: IconButton(
        icon: const Icon(Icons.dialpad),
        tooltip: 'Open numeric keypad',
        onPressed: enabled ? () => _openKeypad(context) : null,
      ),
    ),
    enabled: enabled,
    readOnly: true,
    obscureText: obscureText,
    enableInteractiveSelection: false,
    validator: validator,
    onTap: enabled ? () => _openKeypad(context) : null,
  );
}
