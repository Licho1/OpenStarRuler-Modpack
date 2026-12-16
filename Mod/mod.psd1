@{
	# Mod name. Shown in the game's mod list and used as the Workshop title.
	Name = "Licho's Edition"
	# Folder name of the built mod (dist\<Folder>). Players never see it.
	Folder = "LichosEdition"
	# $true: the mod contains the whole OpenSR Modpack with our changes and needs nothing else.
	# $false: the mod contains only our changes and derives from Parent (players install both).
	Standalone = $true
	# Parent mod, used only by a derived build.
	Parent = "OpenSR Modpack"
	# Steam Workshop item of the parent mod.
	ParentWorkshopId = "2340626368"
	# Commit of the upstream Modpack that is published as ParentWorkshopId
	# (OpenSR Modpack v1.2.0). The mod contains the files of OpenSR\ that differ from it.
	# Change it when the Workshop Modpack is updated.
	ParentCommit = "e57cfd4439546dccb62255021d0fdcfb1c677152"
	# Steam Workshop item of this mod. Empty until the first upload; tools\publish-mod.ps1 fills it in.
	WorkshopId = "3857267948"
}
