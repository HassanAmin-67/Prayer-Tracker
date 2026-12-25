import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'theme.dart';

const greetingLine = 'Assalam O Alaikum,';
const _nameKey = 'user_name';

// The name the user typed in, or empty if the app has not asked yet
String userName(SharedPreferences prefs) => prefs.getString(_nameKey) ?? '';

Future<void> saveUserName(SharedPreferences prefs, String name) =>
    prefs.setString(_nameKey, name.trim());

// The first screen: shown until the user has given a name
class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key, required this.prefs, required this.onDone});
  final SharedPreferences prefs;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: c.accent,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Icon(Icons.mosque_outlined, size: 34, color: c.onAccent),
            ),
            const SizedBox(height: 24),
            Text(
              'Assalam O Alaikum',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                color: c.text,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'What should we call you?',
              style: TextStyle(fontSize: 16, color: c.subtle),
            ),
            const SizedBox(height: 24),
            NameForm(prefs: prefs, button: 'Get started', onSaved: onDone),
          ],
        ),
      ),
    );
  }
}

// Changes the name later, from Settings. Returns true if it was saved.
Future<bool> changeName(BuildContext context, SharedPreferences prefs) async {
  final saved = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Your name'),
      scrollable: true,
      content: SizedBox(
        width: 320,
        child: NameForm(
          prefs: prefs,
          button: 'Save',
          onSaved: () => Navigator.pop(d, true),
        ),
      ),
    ),
  );
  return saved ?? false;
}

class NameForm extends StatefulWidget {
  const NameForm({
    super.key,
    required this.prefs,
    required this.button,
    required this.onSaved,
  });
  final SharedPreferences prefs;
  final String button;
  final VoidCallback onSaved;

  @override
  State<NameForm> createState() => _NameFormState();
}

class _NameFormState extends State<NameForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: userName(widget.prefs));

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    await saveUserName(widget.prefs, _name.text);
    if (mounted) widget.onSaved();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: _name,
            autofocus: true,
            maxLength: 40,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            autovalidateMode: AutovalidateMode.onUserInteractionIfError,
            onFieldSubmitted: (_) => _save(),
            decoration: InputDecoration(
              labelText: 'Your name',
              counterText: '',
              filled: true,
              fillColor: c.card,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            validator: (name) =>
                name!.trim().isEmpty ? 'Enter your name' : null,
          ),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            onPressed: _save,
            child: Text(widget.button),
          ),
        ],
      ),
    );
  }
}
