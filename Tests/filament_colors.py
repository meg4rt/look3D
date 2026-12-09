"""Generate a small Bambu-style 3MF fixture for filament color rendering tests."""
from pathlib import Path
import sys
import zipfile

CORE = "http://schemas.microsoft.com/3dmanufacturing/core/2015/02"
REL = "http://schemas.openxmlformats.org/package/2006/relationships"
MODEL_REL = "http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"


def create_fixture(path: Path) -> None:
    model = f'''<?xml version="1.0" encoding="UTF-8"?>
<model xmlns="{CORE}" unit="millimeter">
  <resources>
    <object id="1" type="model" name="Inherited"><mesh>
      <vertices><vertex x="0" y="0" z="0"/><vertex x="20" y="0" z="0"/><vertex x="0" y="20" z="0"/></vertices>
      <triangles><triangle v1="0" v2="1" v3="2"/></triangles>
    </mesh></object>
    <object id="2" type="model" name="Override"><mesh>
      <vertices><vertex x="0" y="0" z="0"/><vertex x="20" y="0" z="0"/><vertex x="0" y="20" z="0"/></vertices>
      <triangles><triangle v1="0" v2="1" v3="2"/></triangles>
    </mesh></object>
    <object id="10" type="model"><components>
      <component objectid="1" transform="1 0 0 0 1 0 0 0 1 0 0 0"/>
      <component objectid="2" transform="1 0 0 0 1 0 0 0 1 24 0 0"/>
    </components></object>
  </resources>
  <build><item objectid="10"/></build>
</model>'''
    relationships = (
        f'<Relationships xmlns="{REL}"><Relationship Target="/3D/3dmodel.model" '
        f'Id="r1" Type="{MODEL_REL}"/></Relationships>'
    )
    settings = '''<?xml version="1.0" encoding="UTF-8"?>
<config><object id="10"><metadata key="extruder" value="2"/>
  <part id="2" subtype="normal_part"><metadata key="extruder" value="1"/></part>
</object></config>'''
    project = '{"filament_colour":["#FF0000","#00FF00"]}'
    content_types = (
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="model" ContentType="application/vnd.ms-package.3dmanufacturing-3dmodel+xml"/>'
        '</Types>'
    )
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as archive:
        archive.writestr("[Content_Types].xml", content_types)
        archive.writestr("_rels/.rels", relationships)
        archive.writestr("3D/3dmodel.model", model)
        archive.writestr("Metadata/model_settings.config", settings)
        archive.writestr("Metadata/project_settings.config", project)


if __name__ == "__main__":
    create_fixture(Path(sys.argv[1]))
