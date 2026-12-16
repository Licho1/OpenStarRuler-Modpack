//Dialog for diplomacy popups that shows the other empire's portrait, flag
//and name next to the message. Buttons work like QuestionDialog: the
//callback gets the index of the pressed button, or -1 when closed.
import dialogs.Dialog;
import dialogs.QuestionDialog;
import elements.GuiButton;
import elements.GuiMarkupText;
import elements.GuiEmpire;
import util.formatting;

export EmpirePopupDialog;

const int EMPIRE_POPUP_WIDTH = 600;
const int EMPIRE_POPUP_PICTURE = 150;

class EmpirePopupDialog : Dialog {
	QuestionDialogCallback@ callback;
	GuiEmpire@ picture;
	GuiMarkupText@ message;
	GuiButton@[] buttons;

	EmpirePopupDialog(const string& title, Empire@ emp, const string& text,
			QuestionDialogCallback@ cb, const Color& titleColor = Color(0x00bffeff)) {
		@callback = cb;
		super(null);
		width = EMPIRE_POPUP_WIDTH;
		addTitle(title, color=titleColor);

		int top = 26 + DIALOG_PADDING;
		int textLeft = DIALOG_PADDING;
		if(emp !is null) {
			@picture = GuiEmpire(window, recti_area(vec2i(DIALOG_PADDING, top),
						vec2i(EMPIRE_POPUP_PICTURE, EMPIRE_POPUP_PICTURE)), emp);
			textLeft += EMPIRE_POPUP_PICTURE + DIALOG_PADDING * 2;
		}

		string header;
		if(emp !is null) {
			header = format("[font=Subtitle][color=$1]$2[/color][/font]",
					toString(emp.color), bbescape(emp.name));
			if(emp.RaceName.length != 0)
				header += "\n[color=#aaa]"+bbescape(emp.RaceName)+"[/color]";
			header += "\n\n";
		}

		@message = GuiMarkupText(window, recti(textLeft, top, width - DIALOG_PADDING, top + 50), header + text);

		int contentHeight = message.size.height;
		if(picture !is null)
			contentHeight = max(contentHeight, EMPIRE_POPUP_PICTURE);
		height = top + contentHeight + DIALOG_PADDING + DIALOG_BUTTON_ROW + DIALOG_PADDING;
		updatePosition();
	}

	void addButton(const string& str, const Color& color = colors::White) {
		GuiButton@ btn = GuiButton(window, recti(vec2i(), vec2i(130, DIALOG_BUTTON_HEIGHT)), str);
		btn.color = color;
		buttons.insertLast(btn);

		//Buttons in a row at the bottom right, first button on the left
		int x = width - DIALOG_PADDING - buttons.length * (130 + DIALOG_PADDING) + DIALOG_PADDING;
		for(uint i = 0, cnt = buttons.length; i < cnt; ++i) {
			buttons[i].position = vec2i(x, height - DIALOG_BUTTON_ROW);
			x += 130 + DIALOG_PADDING;
		}
	}

	void close() {
		close(-1);
	}

	void close(int answer) {
		if(Closed)
			return;
		if(callback !is null)
			callback.questionCallback(null, answer);
		Dialog::close();
	}

	bool onGuiEvent(const GuiEvent& event) {
		if(Closed)
			return false;
		if(event.type == GUI_Clicked) {
			for(uint i = 0, cnt = buttons.length; i < cnt; ++i) {
				if(buttons[i] is cast<GuiButton@>(event.caller)) {
					close(i);
					return true;
				}
			}
		}
		return Dialog::onGuiEvent(event);
	}
};
