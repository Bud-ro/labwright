with Interfaces;
with Lw.Rows; use Lw.Rows;

package Lw.Table_Rows with
  Pure
is

   type I16 is new Interfaces.Integer_16;
   type I64 is new Interfaces.Integer_64;
   type F32_Bits is mod 2 ** 32;
   type F64_Bits is mod 2 ** 64;

   type Text_Block_Row is record
      Section, Form, Value : U32;
      Text : Span;
      Texts_First, Texts_Count, Words_First, Words_Count, Slack : U32;
      Rest : Span;
   end record with Convention => C;

   type Text_Block_Row_Array is array (Index range <>) of Text_Block_Row;

   type Number_Block_Row is record
      Section, Form, Value, Words_First, Words_Count, Records_First, Records_Count : U32;
      Rest : Span;
   end record with Convention => C;

   type Number_Block_Row_Array is array (Index range <>) of Number_Block_Row;

   type Number_Record_Row is record
      Word, Second, Byte : U32;
   end record with Convention => C;

   type Number_Record_Row_Array is array (Index range <>) of Number_Record_Row;

   type Digest_Row is record
      Section, Form, Version : U32;
      Digest, Second, Third, Rest : Span;
   end record with Convention => C;

   type Digest_Row_Array is array (Index range <>) of Digest_Row;

   type Version_Row is record
      Section, Version : U32;
      Region, Reserved : U16;
      Version_Text, Info_Text, Rest : Span;
   end record with Convention => C;

   type Version_Row_Array is array (Index range <>) of Version_Row;

   type Save_Record_Row is record
      Section, Version, Status_Flags, Option_Flags, Flags12, State_Flags, Unknown28 : U32;
      Execution_System : I32;
      Front_Panel_Grid, Block_Diagram_Grid : U32;
      Unknown16, Window_Flags, Hidden_Buttons, Front_Panel_Flags, Priority, Vi_Type, Region, Control_Style : U16;
      Unknown40, Unknown44, Unknown48 : U32;
      Unknown52, Unknown80, Digest96 : Span;
      Tail_Form, Unknown112, Unknown116, Unknown136, Unknown140 : U32;
      Unknown120, Digest144, Tail : Span;
   end record with Convention => C;

   type Save_Record_Row_Array is array (Index range <>) of Save_Record_Row;

   type History_Row is record
      Section, Format_Version, Flags, Revision, Reserved12, Reserved28, Reserved32 : U32;
      Top, Left, Bottom, Right : I16;
      Unknown16, Unknown36 : U32;
   end record with Convention => C;

   type History_Row_Array is array (Index range <>) of History_Row;

   type Font_Table_Row is record
      Section : U32;
      Version, Platform, Predefined_Slots, Reserved : U16;
      Fonts_First, Fonts_Count : U32;
      Rest : Span;
   end record with Convention => C;

   type Font_Table_Row_Array is array (Index range <>) of Font_Table_Row;

   type Font_Row is record
      Name_Offset : U32;
      Size : U16;
      Flags, Style : U8;
      Weight, Resolved_Size, Metric_A, Metric_B : U16;
      Name : Span;
   end record with Convention => C;

   type Font_Row_Array is array (Index range <>) of Font_Row;

   type Type_Ref_Row is record
      Section, Form, Index, Pool : U32;
      Rest : Span;
   end record with Convention => C;

   type Type_Ref_Row_Array is array (Index range <>) of Type_Ref_Row;

   type Icon_Row is record
      Section, Bits : U32;
      Pixels : Span;
   end record with Convention => C;

   type Icon_Row_Array is array (Index range <>) of Icon_Row;

   type Image_Row is record
      Section, Form : U32;
      Width, Height, Depth, Unknown16 : U16;
      Pixel_Bytes : I32;
      Picture, Length12, Length18, Unknown40 : U32;
      Unknown44, Unknown46 : U16;
      Head, Pixels, Trailer : Span;
   end record with Convention => C;

   type Image_Row_Array is array (Index range <>) of Image_Row;

   type Picture_Row is record
      Section, Form, Width, Height, Ticks_Per_Second, Layer_Count, Frame_Count, Play_Time, Simplicity_Profile : U32;
      Bit_Depth, Colour_Type, Compression, Filter, Interlace, Reserved : U16;
      Chunks_First, Chunks_Count : U32;
      Rest : Span;
   end record with Convention => C;

   type Picture_Row_Array is array (Index range <>) of Picture_Row;

   type Picture_Chunk_Row is record
      Type_Of : U32;
      Data : Span;
   end record with Convention => C;

   type Picture_Chunk_Row_Array is array (Index range <>) of Picture_Chunk_Row;

   type Code_Row is record
      Section, Form, Architecture, Unknown0, Table_At, Unknown12, Unknown16, Unknown24, Unknown28, Fill : U32;
      Trailer_Unknown4, Trailer_Fill, Counted, Regions_First, Regions_Count, Imports_First, Imports_Count : U32;
      Texts_First, Texts_Count : U32;
      Entries, Pages, Image : Span;
   end record with Convention => C;

   type Code_Row_Array is array (Index range <>) of Code_Row;

   type Code_Region_Row is record
      Offset : U32;
      Bytes : Span;
      Fixups_First, Fixups_Count : U32;
   end record with Convention => C;

   type Code_Region_Row_Array is array (Index range <>) of Code_Region_Row;

   type Code_Import_Row is record
      Id, Group : U16;
      Fixups_First, Fixups_Count : U32;
   end record with Convention => C;

   type Code_Import_Row_Array is array (Index range <>) of Code_Import_Row;

   type Code_Fixup_Row is record
      Kind, Region : U16;
      Offset, Addend : U32;
   end record with Convention => C;

   type Code_Fixup_Row_Array is array (Index range <>) of Code_Fixup_Row;

   type Tag_Store_Row is record
      Section, Form, Framing, Objects_First, Objects_Count, Entries_First, Entries_Count : U32;
      Rest : Span;
   end record with Convention => C;

   type Tag_Store_Row_Array is array (Index range <>) of Tag_Store_Row;

   type Tag_Entry_Row is record
      Name : Span;
      Variant_First, Variant_Count : U32;
      Value : Span;
   end record with Convention => C;

   type Tag_Entry_Row_Array is array (Index range <>) of Tag_Entry_Row;

   type Variant_Row is record
      Section, Version, Pool_First, Pool_Count : U32;
      Name, Data, Classed : Span;
      Edits_First, Edits_Count, Attributes_First, Attributes_Count : U32;
   end record with Convention => C;

   type Variant_Row_Array is array (Index range <>) of Variant_Row;

   type Icon_Edit_Row is record
      Version : Span;
      Class_First, Class_Count : U32;
      Class_Major, Class_Minor, Class_Fix, Class_Build, Unknown0, Unknown2 : U16;
      Path_Type, Path_First, Path_Count : U32;
      Composite : Span;
      Layers_First, Layers_Count, Texts_First, Texts_Count, Words_First, Words_Count : U32;
      Font : Span;
      Bytes_First, Bytes_Count : U32;
   end record with Convention => C;

   type Icon_Edit_Row_Array is array (Index range <>) of Icon_Edit_Row;

   type Icon_Layer_Row is record
      Class_First, Class_Count : U32;
      Class_Major, Class_Minor, Class_Fix, Class_Build : U16;
      Unknown0, Unknown4 : I32;
      Name : Span;
      Unknown_End0, Unknown_End1 : U8;
      Unknown_End2 : U16;
      Form : U32;
      Top, Left, Bottom, Right : I16;
      Depth, Unknown28 : U16;
      Unknown20, Unknown24 : U32;
      Pixels, Mask, Picture : Span;
   end record with Convention => C;

   type Icon_Layer_Row_Array is array (Index range <>) of Icon_Layer_Row;

   type Print_Row is record
      Section, Zero0, Unknown4, Zero16, Zero24 : U32;
      Pixels_Per_Point, Margin_Top, Margin_Left, Margin_Bottom, Margin_Right, Half116 : F32_Bits;
      Printable_Height_Pixels, Printable_Width_Pixels, Printable_Height_Points, Printable_Width_Points : U16;
      Printable_Height_Points_Again, Printable_Width_Points_Again : U16;
      Unknown8, Unknown12, Unknown36, Unknown40, Unknown44, Unknown76, Unknown80, Unknown84, Unknown88 : U32;
      Unknown108, Extra_First, Extra_Count : U32;
   end record with Convention => C;

   type Print_Row_Array is array (Index range <>) of Print_Row;

   type Metafile_Row is record
      Section : U32;
      Bounds_Left, Bounds_Top, Bounds_Right, Bounds_Bottom, Frame_Left, Frame_Top, Frame_Right, Frame_Bottom : I32;
      Version, File_Bytes, Record_Count : U32;
      Handle_Count, Reserved : U16;
      Description_Length, Description_Offset, Palette_Entries, Device_Width, Device_Height, Device_Width_Mm : U32;
      Device_Height_Mm : U32;
      Header_Rest : Span;
      Records_First, Records_Count : U32;
      Rest : Span;
   end record with Convention => C;

   type Metafile_Row_Array is array (Index range <>) of Metafile_Row;

   type Metafile_Record_Row is record
      Type_Of : U32;
      Parameters : Span;
      Words_First, Words_Count : U32;
      Bitmap_Info, Bits, Windows_Metafile : Span;
   end record with Convention => C;

   type Metafile_Record_Row_Array is array (Index range <>) of Metafile_Record_Row;

   type Text_Record_Row is record
      Section, Unknown8, Background, Zero36 : U32;
      Top, Left, Bottom, Right : I16;
      Unknown0, Unknown4, Unknown20, Unknown24, Unknown28, Unknown32, Unknown44, Unknown48, Unknown52 : U32;
      Unknown56, Unknown60, Unknown64, Unknown68, Runs_First, Runs_Count : U32;
   end record with Convention => C;

   type Text_Record_Row_Array is array (Index range <>) of Text_Record_Row;

   type C_Heap_Row is record
      Section : U32;
      Records_First, Records_Count : U32;
      Tail : Span;
      Values_First, Values_Count : U32;
   end record with Convention => C;

   type C_Heap_Row_Array is array (Index range <>) of C_Heap_Row;

   type Directory_Row is record
      Section, Unknown0, Version, Unknown12, Unknown16, Entries_First, Entries_Count : U32;
   end record with Convention => C;

   type Directory_Row_Array is array (Index range <>) of Directory_Row;

   type Directory_Entry_Row is record
      Id, Kind, Version, Unknown12, Unknown16, Unknown20, Unknown24, Unknown28 : U32;
      Name : Span;
   end record with Convention => C;

   type Directory_Entry_Row_Array is array (Index range <>) of Directory_Entry_Row;

   type Object_Row is record
      Oid, Record_Of, Parent, End_Of : U32;
      Class_Code : U16;
      Heap, Role : U8;
      Flags : U32;
      Left, Top, Right, Bottom : I32;
      Has_Bounds, Depth : U16;
      Carries, Carries_Basis : U8;
      Holds_Terminals : U16;
      Label : Span;
      Short_Text, Type_Of, Background, Foreground, Content, Chrome : U32;
   end record with Convention => C;

   type Object_Row_Array is array (Index range <>) of Object_Row;

   type Reference_Row is record
      Owner, Record_Of, Target_Oid, Target, Kind : U32;
   end record with Convention => C;

   type Reference_Row_Array is array (Index range <>) of Reference_Row;

   type Node_Row is record
      Object, Kind, What, Variant, Frame, Inside, Terminals_First, Terminals_Count, Candidates : U32;
      Text, Path : Span;
      Path_Base, Path_Parts_First, Path_Parts_Count : U32;
   end record with Convention => C;

   type Node_Row_Array is array (Index range <>) of Node_Row;

   type Terminal_Row is record
      Object, Node, Index, Wire, Stands_For, Type_Of : U32;
      Direction, Role, Flags, Reserved : U8;
      Pair, Frame, Border, Part_Flags, Glyph : U32;
      Name : Span;
      Attach_X, Attach_Y, Left, Top, Right, Bottom : I32;
   end record with Convention => C;

   type Terminal_Row_Array is array (Index range <>) of Terminal_Row;

   type Wire_Row is record
      Object : U32;
      Type_Code, Dimensions, Fidelity, Known, Depth, Reserved0, Reserved1, Reserved2 : U8;
      Type_Of, Frame, Inside, Net, Net_Type : U32;
      Net_Carries, Net_Reserved0, Net_Reserved1, Net_Reserved2 : U8;
      Net_Flags, Source, Ends_First, Ends_Count, Segments_First, Segments_Count : U32;
   end record with Convention => C;

   type Wire_Row_Array is array (Index range <>) of Wire_Row;

   type Wire_End_Row is record
      Wire, Terminal, Object, Oid, Type_Of, Has : U32;
      Anchor_Left, Anchor_Top, Anchor_Right, Anchor_Bottom, Meets_Left, Meets_Top, Meets_Right, Meets_Bottom : I32;
      Segment, Segment_Point, Placed : U32;
      Heading_X, Heading_Y : I32;
   end record with Convention => C;

   type Wire_End_Row_Array is array (Index range <>) of Wire_End_Row;

   type Wire_Segment_Row is record
      From_X, From_Y, To_X, To_Y : I32;
      From_Junction, To_Junction : U16;
   end record with Convention => C;

   type Wire_Segment_Row_Array is array (Index range <>) of Wire_Segment_Row;

   type Structure_Row is record
      Object, Kind, Frames_First, Frames_Count, Shown, Default_Frame : U32;
      Label : Span;
      Label_Short : U32;
   end record with Convention => C;

   type Structure_Row_Array is array (Index range <>) of Structure_Row;

   type Frame_Row is record
      Object, Structure, Index, Ranges_First, Ranges_Count, Flags : U32;
   end record with Convention => C;

   type Frame_Row_Array is array (Index range <>) of Frame_Row;

   type Case_Range_Row is record
      Low, High : I32;
      Low_Bound, High_Bound : U8;
      Text_Form : U16;
      Text, High_Text : Span;
      Order : U32;
   end record with Convention => C;

   type Case_Range_Row_Array is array (Index range <>) of Case_Range_Row;

   type Constant_Row is record
      Object, Type_Of : U32;
      Kind, By_Type : U8;
      Reserved : U16;
      First_Shown : U32;
      Integer : I64;
      Number : F64_Bits;
      Text, Raw, Label : Span;
      Label_Short, Format, Elements_First, Elements_Count, Dims_First, Dims_Count, Parts_First, Parts_Count : U32;
      Path_Base, Reserved2 : U32;
      Fraction : U64;
   end record with Convention => C;

   type Constant_Row_Array is array (Index range <>) of Constant_Row;

   type Control_Row is record
      Object, Display, Type_Of, Pane_Terminal : U32;
      Indicator, Range_Of : U8;
      Reserved : U16;
      Items_First, Items_Count, Diagram_Terminal : U32;
      Minimum, Maximum : F64_Bits;
   end record with Convention => C;

   type Control_Row_Array is array (Index range <>) of Control_Row;

   type Draw_Row is record
      Object, Flags, Part : U32;
      Left, Top, Right, Bottom : I32;
      Wire, Glyph, Target : U32;
      Target_Left, Target_Top, Target_Right, Target_Bottom : I32;
   end record with Convention => C;

   type Draw_Row_Array is array (Index range <>) of Draw_Row;

   type Dependency_Name_Row is record
      Link, Texts_First, Texts_Count : U32;
   end record with Convention => C;

   type Dependency_Name_Row_Array is array (Index range <>) of Dependency_Name_Row;

   type Link_Path_Row is record
      Link, Part, Base, Parts_First, Parts_Count, In_Vi_Lib : U32;
   end record with Convention => C;

   type Link_Path_Row_Array is array (Index range <>) of Link_Path_Row;

   type Type_View_Row is record
      Resolved, Element, Members_First, Members_Count, Flags : U32;
   end record with Convention => C;

   type Type_View_Row_Array is array (Index range <>) of Type_View_Row;

   type Type_Member_Row is record
      Type_Of : U32;
   end record with Convention => C;

   type Type_Member_Row_Array is array (Index range <>) of Type_Member_Row;

   type Pane_Slot_Row is record
      Type_Of, Control : U32;
   end record with Convention => C;

   type Pane_Slot_Row_Array is array (Index range <>) of Pane_Slot_Row;

   type Summary_Row is record
      Name, Title : Span;
      Version : U32;
      Major : U16;
      Minor, Patch : U8;
      Libraries_First, Libraries_Count, Diagram, Panel, Text_Encoding, Text_Encoding_Basis : U32;
   end record with Convention => C;

   type Summary_Row_Array is array (Index range <>) of Summary_Row;

   type Utf8_Text_Row is record
      Source, Utf8 : Span;
   end record with Convention => C;

   type Utf8_Text_Row_Array is array (Index range <>) of Utf8_Text_Row;

   type Coverage_Row is record
      Section, Bytes, Undecoded : U32;
   end record with Convention => C;

   type Coverage_Row_Array is array (Index range <>) of Coverage_Row;

   type Object_Text_Row is record
      Object, Kind : U32;
      Text : Span;
   end record with Convention => C;

   type Object_Text_Row_Array is array (Index range <>) of Object_Text_Row;

   type Label_Row is record
      Object, Owner, Flags, Font, Runs_First, Runs_Count : U32;
   end record with Convention => C;

   type Label_Row_Array is array (Index range <>) of Label_Row;

   type Text_Run_Row is record
      Start, Font : U32;
   end record with Convention => C;

   type Text_Run_Row_Array is array (Index range <>) of Text_Run_Row;

   type Tag_Row is record
      Tag : U32;
      Body_Table, Reserved : U16;
      Name, Doc : Span;
   end record with Convention => C;

   type Tag_Row_Array is array (Index range <>) of Tag_Row;

   type Class_Row is record
      Code, Heap, Role, Standing : U16;
      Name, Key : Span;
   end record with Convention => C;

   type Class_Row_Array is array (Index range <>) of Class_Row;

   type Attribute_Row is record
      Id, Space, Value, Standing : U16;
      Name : Span;
   end record with Convention => C;

   type Attribute_Row_Array is array (Index range <>) of Attribute_Row;

   type Type_Code_Row is record
      Code, Shape : U8;
      Standing : U16;
      Family : U32;
      Name : Span;
   end record with Convention => C;

   type Type_Code_Row_Array is array (Index range <>) of Type_Code_Row;

   type Link_Kind_Row is record
      Kind, Standing : U32;
      Name : Span;
   end record with Convention => C;

   type Link_Kind_Row_Array is array (Index range <>) of Link_Kind_Row;

   type Named_Code_Row is record
      Code, Standing : U32;
      Name : Span;
   end record with Convention => C;

   type Named_Code_Row_Array is array (Index range <>) of Named_Code_Row;

   type Primitive_Row is record
      Id, Standing : U32;
      Name, Basis : Span;
   end record with Convention => C;

   type Primitive_Row_Array is array (Index range <>) of Primitive_Row;

   type Primitive_Terminal_Row is record
      Id : U32;
      Terminal, By_Class : U16;
      Width, Height, Dx, Dy : I16;
   end record with Convention => C;

   type Primitive_Terminal_Row_Array is array (Index range <>) of Primitive_Terminal_Row;

   type Rule_Info_Row is record
      Rule, Table : U16;
      Reserved : U32;
      Name, Doc : Span;
   end record with Convention => C;

   type Rule_Info_Row_Array is array (Index range <>) of Rule_Info_Row;

   type Enum_Value_Row is record
      Type_Of, Name, Doc : Span;
      Value, Is_Flag : U32;
   end record with Convention => C;

   type Enum_Value_Row_Array is array (Index range <>) of Enum_Value_Row;

end Lw.Table_Rows;
