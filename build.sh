#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p generated
cd generated
cat > ScriptEngine.java <<'ABDO_SOURCE_EOF'
package com.abdo.keyboard;

import java.util.ArrayList;
import java.util.List;

/** Pure Java, finite, resumable script cursor. No Android dependencies. */
public final class ScriptEngine {
    public final List<String> lines = new ArrayList<String>();
    public int line, offset;
    public boolean awaitingClear, done;
    public ScriptEngine(String script) {
        String[] all = script.replace("\r\n", "\n").replace('\r', '\n').split("\n", -1);
        for (String s : all) if (s.trim().length() > 0) lines.add(s);
        done = lines.isEmpty();
    }
    public String chunk(int speed, boolean repeated) {
        if (done || awaitingClear) return "";
        String s = lines.get(line);
        if (offset >= s.length()) return "";
        if (speed == 0) return s.substring(offset);
        int end = offset + Character.charCount(s.codePointAt(offset));
        if (repeated) {
            int cp = s.codePointAt(offset), run = end, count = 1;
            while (run < s.length() && s.codePointAt(run) == cp) {
                run += Character.charCount(cp); count++;
            }
            if (count >= 5) end = run;
        }
        return s.substring(offset, end);
    }
    public void accepted(String chunk) { offset += chunk.length(); }
    public boolean needsSend() { return !done && offset == lines.get(line).length() && !awaitingClear; }
    public void cleared() {
        if (!awaitingClear) return;
        line++; offset = 0; awaitingClear = false; done = line >= lines.size();
    }
}

ABDO_SOURCE_EOF
cat > TestEngine.java <<'ABDO_SOURCE_EOF'
package com.abdo.keyboard;
public final class TestEngine {
    static void check(boolean b) { if (!b) throw new AssertionError(); }
    public static void main(String[] args) {
        ScriptEngine e = new ScriptEngine("أول حرفين\n\nثاني سطر\r\nههههه😀😀");
        check(e.lines.size() == 3);
        check(e.chunk(20, true).equals("أ"));
        e.accepted(e.chunk(20, true)); check(e.offset == 1);
        check(e.chunk(0, true).equals("ول حرفين"));
        e.accepted(e.chunk(0, true)); check(e.needsSend());
        e.awaitingClear = true; check(e.chunk(0, true).isEmpty()); e.cleared();
        check(e.chunk(0, false).equals("ثاني سطر"));
        e.accepted(e.chunk(0, false)); e.awaitingClear = true; e.cleared();
        check(e.chunk(20, true).equals("ههههه")); e.accepted("ههههه");
        check(e.chunk(20, true).equals("😀")); e.accepted("😀");
        check(e.chunk(20, false).equals("😀")); e.accepted("😀");
        e.awaitingClear = true; e.cleared(); check(e.done);
        check(new ScriptEngine("\n  \n").done);
        ScriptEngine p = new ScriptEngine("abcdef");
        p.accepted("a"); check(p.chunk(20, false).equals("b"));
        System.out.println("PASS: 17 cursor assertions, Arabic, zero mode, emoji, repeats, finite completion, resume");
    }
}

ABDO_SOURCE_EOF
cat > MainActivity.java <<'ABDO_SOURCE_EOF'
package com.abdo.keyboard;

import android.app.Activity;
import android.content.*;
import android.os.Bundle;
import android.provider.Settings;
import android.text.InputType;
import android.view.*;
import android.view.inputmethod.InputMethodManager;
import android.widget.*;

public final class MainActivity extends Activity {
    private EditText script, trigger, speed;
    private CheckBox repeat, highlight;
    private SharedPreferences prefs;
    public void onCreate(Bundle b) {
        super.onCreate(b);
        prefs = getSharedPreferences("local", MODE_PRIVATE);
        ScrollView scroll = new ScrollView(this);
        LinearLayout box = new LinearLayout(this); box.setOrientation(1);
        int pad = (int)(18 * getResources().getDisplayMetrics().density);
        box.setPadding(pad,pad,pad,pad); box.setLayoutDirection(View.LAYOUT_DIRECTION_RTL);
        scroll.addView(box); setContentView(scroll);
        TextView title = label(box, "كيبورد عبدو بوليس", 25);
        label(box,"محلي وخفيف • Android 4.4+ • بدون إنترنت أو خدمة وصول",14);
        label(box,"١. الجمل (كل سطر رسالة واحدة)",18);
        script = field(box,prefs.getString("script", ""),"اكتب الجمل هنا", InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE);
        script.setMinLines(5); script.setGravity(Gravity.TOP | Gravity.RIGHT);
        label(box,"٢. كلمة التشغيل المحلية",18);
        trigger = field(box,prefs.getString("trigger", ""),"كلمة مميزة، ليست كلمة سر حساب",InputType.TYPE_CLASS_TEXT);
        label(box,"تُكتب من هذا الكيبورد ولا تُرسل. أول مرة يبدأ، الثانية توقف مؤقت، الثالثة تكمل. ليست كلمة سر لحماية البيانات.",14);
        label(box,"٣. الزمن بين الحروف (ms)",18);
        speed = field(box,String.valueOf(prefs.getInt("speed",20)),"20",InputType.TYPE_CLASS_NUMBER);
        label(box,"0 = إدخال السطر كاملاً ثم طلب إرساله. 20 = حرف كل 20ms تقريباً. لا انتظار ثابت بين السطور؛ ينتظر الكيبورد إفراغ المحرر قبل المتابعة لمنع ضياع الحروف.",14);
        repeat = new CheckBox(this); repeat.setText("إدخال تكرار ٥ حروف أو أكثر دفعة واحدة"); repeat.setChecked(prefs.getBoolean("repeat",true)); box.addView(repeat);
        highlight = new CheckBox(this); highlight.setText("تمييز زر الحرف أثناء الكتابة التلقائية"); highlight.setChecked(prefs.getBoolean("highlight",true)); box.addView(highlight);
        label(box,"التحكم بكلمة التشغيل: بداية، توقف مؤقت، متابعة من نفس الموضع. اضغط مطولاً ع/EN لفتح الإعدادات. إخفاء الكيبورد يوقفه مؤقتاً، وتغيير الحقل ينهي الجلسة لحماية المحادثة.",14);
        button(box,"حفظ الإعدادات",new View.OnClickListener(){public void onClick(View v){save();}});
        button(box,"١. تفعيل الكيبورد",new View.OnClickListener(){public void onClick(View v){startActivity(new Intent(Settings.ACTION_INPUT_METHOD_SETTINGS));}});
        button(box,"٢. اختيار الكيبورد",new View.OnClickListener(){public void onClick(View v){((InputMethodManager)getSystemService(INPUT_METHOD_SERVICE)).showInputMethodPicker();}});
        button(box,"اختبار الإرسال محلياً (بدون أي رسائل خارجية)",new View.OnClickListener(){public void onClick(View v){startActivity(new Intent(MainActivity.this,SelfTestActivity.class));}});
        label(box,"اختبار آمن داخل التطبيق",20);
        EditText test = field(box,"","جرّب الحروف هنا. هذا الحقل لا يرسل رسائل.",InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE); test.setMinLines(2);
        final TextView testResult=label(box,"عدد رسائل الاختبار المحلي: 0",14);
        test.setSingleLine(true);test.setImeOptions(android.view.inputmethod.EditorInfo.IME_ACTION_SEND);
        test.setOnEditorActionListener(new TextView.OnEditorActionListener(){int count=0;public boolean onEditorAction(TextView v,int action,android.view.KeyEvent event){if(action==android.view.inputmethod.EditorInfo.IME_ACTION_SEND){count++;testResult.setText("عدد رسائل الاختبار المحلي: "+count);v.setText("");return true;}return false;}});
        label(box,"استخدمه فقط في محادثة بموافقة الطرف الآخر. قائمة محدودة لا تتكرر تلقائياً. زر إيقاف دائم، والتشغيل يتوقف عند تغيير الحقل أو إخفاء الكيبورد. الإرسال يعتمد على التطبيق، وقد تحتاج ضبط زر Enter للإرسال. لا يمكن تأكيد وصول الرسالة للشبكة. جرّب رسالة قصيرة أولاً.",15);
        label(box,"الخصوصية: لا صلاحية إنترنت، لا تسجيل لما تكتبه، ولا إرسال لخادم. الجمل وكلمة التشغيل محفوظتان محلياً في مساحة التطبيق الخاصة دون تشفير إضافي. التحذير العام عند تفعيل أي كيبورد من Android طبيعي؛ لا تُدخل كلمات سر حساسة بهذا الكيبورد.",14);
    }
    private TextView label(LinearLayout b,String s,int size){TextView t=new TextView(this);t.setText(s);t.setTextSize(size);t.setPadding(0,12,0,8);b.addView(t);return t;}
    private EditText field(LinearLayout b,String s,String hint,int type){EditText e=new EditText(this);e.setText(s);e.setHint(hint);e.setInputType(type);b.addView(e,new LinearLayout.LayoutParams(-1,-2));return e;}
    private void button(LinearLayout b,String s,View.OnClickListener l){Button v=new Button(this);v.setText(s);v.setOnClickListener(l);b.addView(v,new LinearLayout.LayoutParams(-1,-2));}
    private void save(){
        int ms;
        try {ms=Integer.parseInt(speed.getText().toString());if(ms<0 || ms>60000)throw new NumberFormatException();}
        catch(NumberFormatException e){speed.setError("اكتب رقماً من 0 إلى 60000");return;}
        String t=trigger.getText().toString();
        if(t.length()>64 || t.indexOf('\n')>=0){trigger.setError("حتى 64 حرفاً، بدون سطر جديد");return;}
        prefs.edit().putString("script",script.getText().toString()).putString("trigger",t).putInt("speed",ms).putBoolean("repeat",repeat.isChecked()).putBoolean("highlight",highlight.isChecked()).apply();
        Toast.makeText(this,"تم الحفظ. أعد فتح الكيبورد لتطبيق الإعدادات.",Toast.LENGTH_LONG).show();
    }
}

ABDO_SOURCE_EOF
cat > AbdoIME.java <<'ABDO_SOURCE_EOF'
package com.abdo.keyboard;

import android.inputmethodservice.InputMethodService;
import android.content.*;
import android.graphics.Color;
import android.os.*;
import android.text.InputType;
import android.view.*;
import android.view.inputmethod.*;
import android.widget.*;
import java.util.HashMap;

public final class AbdoIME extends InputMethodService {
    private final Handler handler = new Handler();
    private final HashMap<String,Button> keys = new HashMap<String,Button>();
    private LinearLayout root, grid;
    private TextView status;
    private ScriptEngine engine;
    private String trigger="", pending="", script="";
    private int speed=20;
    private boolean repeat=true, highlight=true, running=false, english=false, symbols=false, armed=false, secret=false, triggerPausedRun=false;
    private long sendStarted;
    private boolean gracefulPause=false;
    private final Runnable step = new Runnable(){public void run(){tick();}};
    public View onCreateInputView(){
        root=new LinearLayout(this);root.setOrientation(1);root.setLayoutDirection(View.LAYOUT_DIRECTION_LTR);root.setBackgroundColor(Color.rgb(14,23,36));root.setPadding(dp(3),dp(5),dp(3),dp(5));
        grid=new LinearLayout(this);grid.setOrientation(1);grid.setLayoutDirection(View.LAYOUT_DIRECTION_LTR);root.addView(grid);buildKeys();return root;
    }
    private android.graphics.drawable.Drawable background(int color){android.graphics.drawable.GradientDrawable d=new android.graphics.drawable.GradientDrawable();d.setColor(color);d.setCornerRadius(dp(7));return new android.graphics.drawable.LayerDrawable(new android.graphics.drawable.Drawable[]{new android.graphics.drawable.ColorDrawable(Color.rgb(14,23,36)),d});}
    private Button add(LinearLayout row,String text,float weight,View.OnClickListener listener){
        Button b=new Button(this);b.setText(text);b.setTextSize(20);b.setTextColor(Color.rgb(236,243,252));b.setPadding(0,0,0,0);b.setMinWidth(0);b.setMinimumWidth(0);b.setAllCaps(false);b.setOnClickListener(listener);
        android.graphics.drawable.StateListDrawable colors=new android.graphics.drawable.StateListDrawable();colors.addState(new int[]{android.R.attr.state_pressed},background(Color.rgb(30,136,229)));colors.addState(new int[]{},background(Color.rgb(36,51,71)));b.setBackground(colors);
        LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(0,dp(49),weight);lp.setMargins(dp(2),dp(3),dp(2),dp(3));row.addView(b,lp);return b;
    }
    private int dp(int n){return (int)(n*getResources().getDisplayMetrics().density+.5f);}
    private void buildKeys(){
        grid.removeAllViews();keys.clear();
        String[] rows=symbols?new String[]{"١ ٢ ٣ ٤ ٥ ٦ ٧ ٨ ٩ ٠","1 2 3 4 5 6 7 8 9 0","! ؟ ، . : ؛ - _ @ #","أ إ آ ء ؤ ئ ى ة ُ َ ِ"}:english?new String[]{"q w e r t y u i o p","a s d f g h j k l","z x c v b n m"}:new String[]{"ض ص ث ق ف غ ع ه خ ح ج","ش س ي ب ل ا ت ن م ك ط","ئ ء ؤ ر ى ة و ز ظ د ذ"};
        for(String line:rows){LinearLayout row=new LinearLayout(this);row.setLayoutDirection(View.LAYOUT_DIRECTION_LTR);grid.addView(row);for(final String s:line.split(" ")){Button b=add(row,s,1,new View.OnClickListener(){public void onClick(View v){manual(s);}});keys.put(s,b);}}
        LinearLayout row=new LinearLayout(this);row.setLayoutDirection(View.LAYOUT_DIRECTION_LTR);grid.addView(row);
        Button language=add(row,"ع/EN",1,new View.OnClickListener(){public void onClick(View v){english=!english;symbols=false;buildKeys();}});
        add(row,"123",1,new View.OnClickListener(){public void onClick(View v){symbols=!symbols;buildKeys();}});
        Button space=add(row,"مسافة",3,new View.OnClickListener(){public void onClick(View v){manual(" ");}});keys.put(" ",space);
        add(row,"⌫",1,new View.OnClickListener(){public void onClick(View v){if(running)pause("توقف للتحرير");if(pending.length()>0){pending=pending.substring(0,pending.offsetByCodePoints(pending.length(),-1));show("كلمة التشغيل: "+pending.length());}else{InputConnection c=getCurrentInputConnection();if(c!=null)c.deleteSurroundingText(1,0);}}});
        Button enter=add(row,"↵",1,new View.OnClickListener(){public void onClick(View v){pause("إرسال يدوي");flushPending();sendDefaultEditorAction(false);}});
        enter.setTextColor(Color.rgb(83,183,255));language.setTextSize(14);
        language.setOnLongClickListener(new View.OnLongClickListener(){public boolean onLongClick(View v){pause("الإعدادات");Intent i=new Intent(AbdoIME.this,MainActivity.class);i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);startActivity(i);return true;}});
    }
    public void onStartInput(EditorInfo info,boolean restarting){
        super.onStartInput(info,restarting);
        if(!restarting){reset("حقل جديد • جاهز");pending="";}
        android.content.SharedPreferences p=getSharedPreferences("local",MODE_PRIVATE);
        script=p.getString("script","");trigger=p.getString("trigger","");speed=p.getInt("speed",20);repeat=p.getBoolean("repeat",true);highlight=p.getBoolean("highlight",true);
        int type=info.inputType & InputType.TYPE_MASK_VARIATION;
        secret=type==InputType.TYPE_TEXT_VARIATION_PASSWORD || type==InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD || type==InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD || ((info.inputType & InputType.TYPE_MASK_CLASS)==InputType.TYPE_CLASS_NUMBER && type==InputType.TYPE_NUMBER_VARIATION_PASSWORD);
    }
    public void onFinishInputView(boolean finishing){pause("توقف عند إخفاء الكيبورد");pending="";super.onFinishInputView(finishing);}
    public void onFinishInput(){reset("انتهى الحقل");pending="";super.onFinishInput();}
    public void onDestroy(){handler.removeCallbacksAndMessages(null);super.onDestroy();}
    private void manual(String s){
        if(running){triggerPausedRun=true;pause("توقف مؤقت أثناء إدخال كلمة التشغيل");}
        if(secret || trigger.length()==0){triggerPausedRun=false;commitManual(s);return;}
        pending+=s;
        while(pending.length()>0 && !trigger.startsWith(pending)){
            triggerPausedRun=false;int n=Character.charCount(pending.codePointAt(0));commitManual(pending.substring(0,n));pending=pending.substring(n);
        }
        if(pending.equals(trigger)){pending="";if(triggerPausedRun){triggerPausedRun=false;gracefulPause=true;running=true;handler.post(step);}else toggle();}
        else if(pending.length()>0)show("كلمة تشغيل محلية: "+pending.length()+" حرف • لا تُرسل");
    }
    private void commitManual(String s){InputConnection c=getCurrentInputConnection();if(c!=null)c.commitText(s,1);}
    private void flushPending(){if(pending.length()>0){commitManual(pending);pending="";}}
    private void show(String s){lastMessage=s;}
    private String lastMessage="";
    private void notice(){android.widget.Toast.makeText(this,lastMessage,android.widget.Toast.LENGTH_SHORT).show();}
    private void pause(String why){running=false;handler.removeCallbacks(step);show(why);}
    private void reset(String why){pause(why);engine=null;armed=false;triggerPausedRun=false;gracefulPause=false;}
    private void toggle(){
        if(running){pause("توقف مؤقت • متابعة من نفس المكان");return;}
        if(secret){show("التشغيل التلقائي غير مسموح في حقل كلمة السر");return;}
        InputConnection c=getCurrentInputConnection();if(c==null){show("لا يوجد حقل إدخال");return;}
        if(engine==null || engine.done){
            engine=new ScriptEngine(script);
            if(engine.done){show("احفظ جملاً في الإعدادات أولاً");notice();return;}
            CharSequence before=c.getTextBeforeCursor(1,0),after=c.getTextAfterCursor(1,0);
            if(before==null || after==null || before.length()>0 || after.length()>0){engine=null;show("ابدأ في حقل فارغ لحماية النص الموجود");notice();return;}
        }
        EditorInfo info=getCurrentInputEditorInfo();
        if(info==null || (info.imeOptions & EditorInfo.IME_MASK_ACTION)!=EditorInfo.IME_ACTION_SEND){
            show("هذا الحقل لا يعلن إجراء إرسال. استخدم الإرسال اليدوي أو فعّل Enter للإرسال بالتطبيق.");notice();return;
        }
        armed=true;
        running=true;if(engine.awaitingClear)sendStarted=SystemClock.uptimeMillis();handler.post(step);
    }
    private void tick(){
        if(!running || engine==null || engine.done)return;
        InputConnection c=getCurrentInputConnection();if(c==null){pause("فُقد الاتصال بالحقل");return;}
        if(engine.awaitingClear){
            CharSequence before=c.getTextBeforeCursor(1,0),after=c.getTextAfterCursor(1,0);
            if(before!=null && after!=null && before.length()==0 && after.length()==0){
                engine.cleared();if(gracefulPause){gracefulPause=false;pause("توقف بعد إرسال الجملة");return;}if(engine.done){running=false;armed=false;show("انتهت القائمة • تحقق من الإرسال داخل التطبيق");return;}
                handler.post(step);return;
            }
            if(SystemClock.uptimeMillis()-sendStarted>2000){pause("لم يفرغ الحقل. أرسل يدوياً ثم تابع.");notice();return;}
            handler.postDelayed(step,16);return;
        }
        String expected=engine.lines.get(engine.line).substring(0,engine.offset);
        CharSequence before=c.getTextBeforeCursor(expected.length()+1,0),after=c.getTextAfterCursor(1,0);
        if(before==null || after==null || !expected.contentEquals(before) || after.length()!=0){pause("تغير نص الحقل أو المؤشر. صحح النص أو اضغط إيقاف ثم ابدأ في حقل فارغ.");return;}
        if(engine.needsSend()){
            engine.awaitingClear=true;sendStarted=SystemClock.uptimeMillis();
            if(!c.performEditorAction(EditorInfo.IME_ACTION_SEND)){pause("رفض التطبيق إجراء إرسال. أرسل يدوياً ثم تابع.");return;}
            handler.post(step);return;
        }
        final String chunk=engine.chunk(speed,repeat);
        if(chunk.length()==0){pause("لا يوجد نص للكتابة");return;}
        if(!c.commitText(chunk,1)){pause("رفض التطبيق الإدخال. لم يتم تجاوز أي حرف.");return;}
        engine.accepted(chunk);show("كتابة تلقائية • السطر "+(engine.line+1)+"/"+engine.lines.size()+" • مؤقت / إيقاف متاحان");
        if(highlight){final Button b=keys.get(new String(Character.toChars(chunk.codePointAt(0))));if(b!=null){b.setPressed(true);handler.postDelayed(new Runnable(){public void run(){b.setPressed(false);}},Math.max(16,Math.min(100,speed)));}}
        handler.postDelayed(step,engine.needsSend()?0:Math.max(0,speed));
    }
}

ABDO_SOURCE_EOF
cat > SelfTestActivity.java <<'ABDO_SOURCE_EOF'
package com.abdo.keyboard;
import android.app.Activity;
import android.os.Bundle;
import android.view.inputmethod.EditorInfo;
import android.widget.*;
public final class SelfTestActivity extends Activity {
 public void onCreate(Bundle state){
  super.onCreate(state);LinearLayout box=new LinearLayout(this);box.setOrientation(1);box.setPadding(12,12,12,12);setContentView(box);
  TextView title=new TextView(this);title.setText("اختبار إرسال محلي • لا يرسل لأي شخص");title.setTextSize(20);box.addView(title);
  final TextView result=new TextView(this);result.setText("الرسائل المستلمة محلياً: 0");result.setTextSize(18);box.addView(result);
  final EditText editor=new EditText(this);editor.setSingleLine(true);editor.setHint("ابدأ هنا من حقل فارغ");editor.setImeOptions(EditorInfo.IME_ACTION_SEND);box.addView(editor);
  final TextView history=new TextView(this);history.setTextSize(18);box.addView(history);
  editor.setOnEditorActionListener(new TextView.OnEditorActionListener(){int count=0;public boolean onEditorAction(TextView v,int action,android.view.KeyEvent e){if(action==EditorInfo.IME_ACTION_SEND){count++;result.setText("الرسائل المستلمة محلياً: "+count);history.append(count+": "+v.getText()+"\n");v.setText("");return true;}return false;}});
 }
}

ABDO_SOURCE_EOF
cat > AndroidManifest.xml <<'ABDO_SOURCE_EOF'
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="com.abdo.keyboard" android:versionCode="2" android:versionName="1.1.0">
    <uses-sdk android:minSdkVersion="19" android:targetSdkVersion="28" />
    <application android:label="كيبورد عبدو بوليس" android:theme="@android:style/Theme.Holo.Light.NoActionBar" android:allowBackup="false" android:supportsRtl="true">
        <activity android:name=".MainActivity" android:exported="true">
            <intent-filter><action android:name="android.intent.action.MAIN"/><category android:name="android.intent.category.LAUNCHER"/></intent-filter>
        </activity>
        <activity android:name=".SelfTestActivity" android:exported="false"/>
        <service android:name=".AbdoIME" android:label="كيبورد عبدو بوليس" android:permission="android.permission.BIND_INPUT_METHOD" android:exported="true">
            <intent-filter><action android:name="android.view.InputMethod"/></intent-filter>
            <meta-data android:name="android.view.im" android:resource="@xml/method"/>
        </service>
    </application>
</manifest>

ABDO_SOURCE_EOF
cat > method.xml <<'ABDO_SOURCE_EOF'
<input-method xmlns:android="http://schemas.android.com/apk/res/android" android:settingsActivity="com.abdo.keyboard.MainActivity">
    <subtype android:label="@string/ime_name" android:imeSubtypeLocale="ar" android:imeSubtypeMode="keyboard"/>
</input-method>

ABDO_SOURCE_EOF
cat > strings.xml <<'ABDO_SOURCE_EOF'
<resources><string name="ime_name">كيبورد عبدو بوليس</string></resources>

ABDO_SOURCE_EOF
#!/usr/bin/env bash
set -euo pipefail
SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
: "${SDK:?Set ANDROID_HOME to an Android SDK with platform 35 and build-tools 35.0.0}"
BT="$SDK/build-tools/35.0.0"
JAR="$SDK/platforms/android-35/android.jar"
rm -rf build; mkdir -p build/classes build/res/xml build/res/values build/dex
cp method.xml build/res/xml/method.xml; cp strings.xml build/res/values/strings.xml
javac -encoding UTF-8 -source 8 -target 8 -d build/tests ScriptEngine.java TestEngine.java
java -cp build/tests com.abdo.keyboard.TestEngine
"$BT/aapt2" compile --dir build/res -o build/resources.zip
"$BT/aapt2" link -o build/base.apk --manifest AndroidManifest.xml -I "$JAR" --java build/gen build/resources.zip
javac -encoding UTF-8 -source 8 -target 8 -classpath "$JAR" -d build/classes MainActivity.java SelfTestActivity.java AbdoIME.java ScriptEngine.java build/gen/com/abdo/keyboard/R.java
jar cf build/classes.jar -C build/classes .
"$BT/d8" --min-api 19 --lib "$JAR" --output build/dex build/classes.jar
cp build/base.apk build/unsigned.apk
(cd build/dex && zip -q ../unsigned.apk classes.dex)
"$BT/zipalign" -f 4 build/unsigned.apk build/aligned.apk
# Persistent LOCAL test key, never uploaded or printed. CI stores no production secret.
KEY="${ABDO_KEYSTORE:-$HOME/.abdo-keyboard/debug.keystore}"
if [ ! -f "$KEY" ]; then
 mkdir -p "$(dirname "$KEY")"
 keytool -genkeypair -keystore "$KEY" -storepass android -keypass android -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 10000 -dname 'CN=Abdo Keyboard Test,O=Local,C=EG'
fi
"$BT/apksigner" sign --ks "$KEY" --ks-key-alias androiddebugkey --ks-pass pass:android --key-pass pass:android --v1-signing-enabled true --v2-signing-enabled true --out build/keyboard-abdo-police.apk build/aligned.apk
"$BT/apksigner" verify --verbose build/keyboard-abdo-police.apk
"$BT/aapt" dump badging build/keyboard-abdo-police.apk | head -12
sha256sum build/keyboard-abdo-police.apk

mkdir -p ../build
cp build/keyboard-abdo-police.apk ../build/keyboard-abdo-police.apk
