import dialogs.InputDialog;
import elements.GuiMarkupText;
import resources;
import orbitals;
import cargo;
import icons;
import util.design_resize;
from overlays.ContextMenu import FinanceDryDock;

export ShipSizeDialog, openShipSizeDialog;

//Asks for the size of a flagship and orders it, at the shipyard or as a dry dock.
class ShipSizeDialog : InputDialog, IInputDialogCallback {
	Object@ buildAt;
	Object@ constructFrom;
	const Design@ design;
	const Design@ preview;
	GuiMarkupText@ info;
	bool canDrydock = false;
	bool useDrydock = false;
	bool forceDrydock = false;
	bool openFinance = false;

	ShipSizeDialog(const Design@ dsg, Object@ at, Object@ from = null, bool drydock = false) {
		@design = dsg;
		@buildAt = at;
		@constructFrom = from;
		super(this, null);

		auto@ module = getOrbitalModule("DryDock");
		canDrydock = at.canBuildOrbitals && module !is null && module.canBuildBy(at);
		forceDrydock = drydock && canDrydock;

		addTitle(format(locale::ORDER_SIZE_TITLE, dsg.name));
		addSpinboxInput(locale::SIZE, defaultValue=dsg.size, step=max(floor(dsg.size / 10.0), 1.0),
			minValue=1, maxValue=MAX_ORDER_SIZE);
		@info = GuiMarkupText(null, recti());
		addLine(info, 72);
	}

	int get_chosenSize() {
		return int(floor(getSpinboxInput(0)));
	}

	void set_chosenSize(int size) {
		cast<GuiSpinbox>(getInput(0)).value = size;
		updatePreview();
	}

	void updatePreview() {
		const Design@ current = getCurrentDesign(design);
		int size = chosenSize;
		if(size == int(current.size))
			@preview = current;
		else
			@preview = makeSizedDesign(current, size, getVariantName(current, size));

		useDrydock = forceDrydock;
		accept.disabled = false;
		string text;
		if(preview.hasFatalErrors()) {
			accept.disabled = true;
			for(uint i = 0, cnt = preview.errorCount; i < cnt; ++i) {
				if(preview.errors[i].fatal)
					text += format("[color=#f00]$1[/color]\n", preview.errors[i].text);
			}
		}
		else {
			int build = 0, maintain = 0;
			double labor = 0;
			getBuildCost(preview, build, maintain, labor, -1, buildAt);
			if(!playerEmpire.canPay(build) && canDrydock)
				useDrydock = true;

			text = format("[img=$1;22/] $2   [img=$3;22/] $4 ($5)\n",
				getSpriteDesc(icons::Money), formatMoney(build, maintain),
				getSpriteDesc(icons::Labor), standardize(labor, true),
				formatTimeRate(labor, buildAt.laborIncome));
			text += getExtraCosts();

			if(useDrydock) {
				text += locale::ORDER_SIZE_DRYDOCK;
			}
			else if(!playerEmpire.canPay(build)) {
				accept.disabled = true;
				text += format("[color=#f00]$1[/color]", locale::ORDER_SIZE_NO_MONEY);
			}
		}
		accept.text = useDrydock ? locale::DRY_DOCK : locale::BUILD;
		info.text = text;
	}

	//Costs of special subsystems. Disables the order if one of them is not available.
	string getExtraCosts() {
		string text;
		for(uint i = 0, cnt = getCargoTypeCount(); i < cnt; ++i) {
			auto@ type = getCargoType(i);
			if(int(type.variable) == -1)
				continue;
			double amount = preview.total(type.variable);
			if(amount > 0)
				text += extraCost(type.icon, amount, buildAt.hasCargo ? buildAt.getCargoStored(type.id) : 0.0);
		}
		text += extraCost(icons::Energy, preview.total(SV_EnergyBuildCost), playerEmpire.EnergyStored);
		text += extraCost(icons::Influence, preview.total(SV_InfluenceBuildCost), playerEmpire.Influence);
		text += extraCost(icons::FTL, preview.total(SV_FTLBuildCost), playerEmpire.FTLStored);
		if(text.length != 0)
			text += "\n";
		return text;
	}

	string extraCost(const Sprite& icon, double amount, double available) {
		if(amount <= 0)
			return "";
		if(available < amount)
			accept.disabled = true;
		return format("[img=$1;22/] [color=$3]$2[/color]   ", getSpriteDesc(icon),
			standardize(amount, true), available < amount ? "#f00" : "#fff");
	}

	void close(bool accepted) override {
		//Enter must not close the dialog when the order is not possible
		if(accepted) {
			updatePreview();
			if(accept.disabled)
				return;
		}
		InputDialog::close(accepted);
		//Only now: closing this dialog gives the keyboard focus back to what had it before
		if(openFinance) {
			openFinance = false;
			FinanceDryDock(design, buildAt, chosenSize, preview);
		}
	}

	void changeCallback(InputDialog@ dialog) {
		updatePreview();
	}

	void inputCallback(InputDialog@ dialog, bool accepted) {
		if(!accepted)
			return;
		if(useDrydock || (ctrlKey && canDrydock))
			openFinance = true;
		else
			buildAt.buildFlagshipSized(design, chosenSize, constructFrom=constructFrom);
	}
};

ShipSizeDialog@ openShipSizeDialog(const Design@ design, Object@ buildAt, Object@ constructFrom = null, bool drydock = false) {
	ShipSizeDialog dialog(design, buildAt, constructFrom, drydock);
	addDialog(dialog);
	dialog.updatePreview();
	dialog.focusInput();
	return dialog;
}
