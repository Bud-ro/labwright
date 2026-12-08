package body Lw.Declared_Layouts is

   function Pack (L : Field_List) return Description is
      D : Description := (Count => L'Length, Items => [others => (K => Zeros, others => <>)]);
   begin
      for I in L'Range loop
         D.Items (I) := L (I);
      end loop;
      return D;
   end Pack;

   function Fields (L : Layout) return Description is
   begin
      return
     (case L is
        when Text_Pascal => Pack ([Pascal_Of (Text_Block_Slot (F_Text)), Rest_Of (Text_Block_Slot (F_Rest))]),
        when Text_Counted =>
          Pack ([Counted_Of (Text_Block_Slot (F_Text)), Slack_Of (Text_Block_Slot (F_Slack)),
                 Rest_Of (Text_Block_Slot (F_Rest))]),
        when Text_Path =>
          Pack ([Magic_Of (Path_Magic), Tail_Of (Be32), Int (Be16, Text_Block_Slot (F_Value)),
                 Many (T_Text, Text_Block_Slot (F_Texts), Prefix, Pascal_Text, Be16),
                 Rest_Of (Text_Block_Slot (F_Rest))]),
        when Text_List =>
          Pack ([Many (T_Text, Text_Block_Slot (F_Texts), Prefix, Pascal_Text), Rest_Of (Text_Block_Slot (F_Rest))]),
        when Text_Symbols =>
          Pack ([Many (T_Text, Text_Block_Slot (F_Texts), Prefix, Counted_Text, Per => Pair),
                 Rest_Of (Text_Block_Slot (F_Rest))]),
        when Text_Slots =>
          Pack ([Many (T_Text, Text_Block_Slot (F_Texts), Prefix, Pascal_Text, Stride => Slot_Len),
                 Rest_Of (Text_Block_Slot (F_Rest))]),
        when Text_Counted_List =>
          Pack ([Many (T_Text, Text_Block_Slot (F_Texts), Until_End, Counted_Text), Rest_Of (Text_Block_Slot (F_Rest))]),
        when Text_Short_List =>
          Pack ([Many (T_Text, Text_Block_Slot (F_Texts), Prefix, Pascal_Text, Be16), Rest_Of (Text_Block_Slot (F_Rest))]),
        when Number_Words =>
          Pack ([Many (T_Word, Number_Block_Slot (F_Words), Fit, Word32), Rest_Of (Number_Block_Slot (F_Rest))]),
        when Number_Cout =>
          Pack ([Many (T_Word, Number_Block_Slot (F_Words), Fixed, Word32, Len => Cout_Words),
                 Rest_Of (Number_Block_Slot (F_Rest))]),
        when Number_Counted =>
          Pack ([Many (T_Word, Number_Block_Slot (F_Words), Prefix, Word32), Rest_Of (Number_Block_Slot (F_Rest))]),
        when Number_Halves =>
          Pack ([Many (T_Word, Number_Block_Slot (F_Words), Until_End, Half_Word),
                 Rest_Of (Number_Block_Slot (F_Rest))]),
        when Number_Little =>
          Pack ([Many (T_Word, Number_Block_Slot (F_Words), Prefix, Little_Half, Le16),
                 Rest_Of (Number_Block_Slot (F_Rest))]),
        when Number_Records =>
          Pack ([Many (T_Number_Record, Number_Block_Slot (F_Records), Prefix, Number_Triple),
                 Rest_Of (Number_Block_Slot (F_Rest))]),
        when Number_Zeros => Pack ([Slack_Of (Number_Block_Slot (F_Value)), Rest_Of (Number_Block_Slot (F_Rest))]),
        when Number_Bytes =>
          Pack ([Many (T_Word, Number_Block_Slot (F_Words), Until_End, Byte_Word),
                 Rest_Of (Number_Block_Slot (F_Rest))]),
        when Number_Little_Words =>
          Pack ([Many (T_Word, Number_Block_Slot (F_Words), Fit, Little_Word), Rest_Of (Number_Block_Slot (F_Rest))]),
        when Digest_Plain =>
          Pack ([Span_Of (Digest_Slot (F_Digest), Digest_Len), Maybe_Of (Digest_Slot (F_Second), Digest_Len),
                 Maybe_Of (Digest_Slot (F_Third), Digest_Len), Rest_Of (Digest_Slot (F_Rest))]),
        when Digest_Versioned =>
          Pack ([Int (Le32, Digest_Slot (F_Version)), Span_Of (Digest_Slot (F_Digest), Digest_Len),
                 Maybe_Of (Digest_Slot (F_Second), Digest_Len), Maybe_Of (Digest_Slot (F_Third), Digest_Len),
                 Rest_Of (Digest_Slot (F_Rest))]),
        when Version_Record =>
          Pack ([Int (Be32, Version_Slot (F_Version)), Int (Be16, Version_Slot (F_Region)),
                 Pascal_Of (Version_Slot (F_Version_Text)), Pascal_Of (Version_Slot (F_Info_Text)),
                 Rest_Of (Version_Slot (F_Rest))]),
        when Save_Record =>
          Pack ([Int (Be32, Save_Record_Slot (F_Version)), Int (Be32, Save_Record_Slot (F_Status_Flags)),
                 Int (Be32, Save_Record_Slot (F_Option_Flags)), Int (Be32, Save_Record_Slot (F_Flags12)),
                 Int (Be16, Save_Record_Slot (F_Unknown16)), Int (Be16, Save_Record_Slot (F_Window_Flags)),
                 Int (Be16, Save_Record_Slot (F_Hidden_Buttons)), Int (Be16, Save_Record_Slot (F_Front_Panel_Flags)),
                 Int (Be32, Save_Record_Slot (F_State_Flags)), Int (Be32, Save_Record_Slot (F_Unknown28)),
                 Int (Be16, Save_Record_Slot (F_Priority)), Int (Be16, Save_Record_Slot (F_Vi_Type)),
                 Int (Be32, Save_Record_Slot (F_Execution_System)), Int (Be32, Save_Record_Slot (F_Unknown40)),
                 Int (Be32, Save_Record_Slot (F_Unknown44)), Int (Be32, Save_Record_Slot (F_Unknown48)),
                 Span_Of (Save_Record_Slot (F_Unknown52), 16), Int (Be32, Save_Record_Slot (F_Front_Panel_Grid)),
                 Int (Be32, Save_Record_Slot (F_Block_Diagram_Grid)), Int (Be16, Save_Record_Slot (F_Region)),
                 Int (Be16, Save_Record_Slot (F_Control_Style)), Span_Of (Save_Record_Slot (F_Unknown80), 16),
                 Maybe_Of (Save_Record_Slot (F_Digest96), Digest_Len)]),
        when Save_Words =>
          Pack ([Int (Be32, Save_Record_Slot (F_Unknown112)), Int (Be32, Save_Record_Slot (F_Unknown116))]),
        when Save_Guid =>
          Pack ([Int (Be32, Save_Record_Slot (F_Unknown112)), Int (Be32, Save_Record_Slot (F_Unknown116)),
                 Span_Of (Save_Record_Slot (F_Unknown120), Digest_Len)]),
        when Save_Guid_Byte =>
          Pack ([Int (Be32, Save_Record_Slot (F_Unknown112)), Int (Be32, Save_Record_Slot (F_Unknown116)),
                 Span_Of (Save_Record_Slot (F_Unknown120), Digest_Len), Int (Byte, Save_Record_Slot (F_Unknown136))]),
        when Save_Guid_Words =>
          Pack ([Int (Be32, Save_Record_Slot (F_Unknown112)), Int (Be32, Save_Record_Slot (F_Unknown116)),
                 Span_Of (Save_Record_Slot (F_Unknown120), Digest_Len), Int (Be32, Save_Record_Slot (F_Unknown136)),
                 Int (Be32, Save_Record_Slot (F_Unknown140))]),
        when Save_Digest =>
          Pack ([Int (Be32, Save_Record_Slot (F_Unknown112)), Int (Be32, Save_Record_Slot (F_Unknown116)),
                 Span_Of (Save_Record_Slot (F_Unknown120), Digest_Len), Int (Be32, Save_Record_Slot (F_Unknown136)),
                 Int (Be32, Save_Record_Slot (F_Unknown140)), Span_Of (Save_Record_Slot (F_Digest144), Digest_Len)]),
        when Save_Other => Pack ([Rest_Of (Save_Record_Slot (F_Tail))]),
        when History =>
          Pack ([Int (Be32, History_Slot (F_Format_Version)), Int (Be32, History_Slot (F_Flags)),
                 Int (Be32, History_Slot (F_Revision)), Int (Be32, History_Slot (F_Reserved12)),
                 Int (Be32, History_Slot (F_Unknown16)), Int (Be16, History_Slot (F_Top)),
                 Int (Be16, History_Slot (F_Left)), Int (Be16, History_Slot (F_Bottom)),
                 Int (Be16, History_Slot (F_Right)), Int (Be32, History_Slot (F_Reserved28)),
                 Int (Be32, History_Slot (F_Reserved32)), Int (Be32, History_Slot (F_Unknown36))]),
        when Font_Head =>
          Pack ([Int (Be16, Font_Table_Slot (F_Version)), Int (Be16, Font_Table_Slot (F_Platform)),
                 Int (Be16, Font_Table_Slot (F_Predefined_Slots)),
                 Many (T_Font, Font_Table_Slot (F_Fonts), Prefix, Font, Be16)]),
        when Icon_Image => Pack ([Rest_Of (Icon_Slot (F_Pixels))]),
        when Image_Short =>
          Pack ([Zeros_Of (4), Int (Be16, Image_Slot (F_Width)), Int (Be16, Image_Slot (F_Height)),
                 Int (Be16, Image_Slot (F_Depth)), Span_Of (Image_Slot (F_Head), 6)]),
        when Image_Long =>
          Pack ([Zeros_Of (4), Int (Be16, Image_Slot (F_Width)), Int (Be16, Image_Slot (F_Height)),
                 Int (Be16, Image_Slot (F_Depth)), Zeros_Of (Image_Zero10), Int (Be32, Image_Slot (F_Length12)),
                 Int (Be16, Image_Slot (F_Unknown16)), Int (Be32, Image_Slot (F_Length18)),
                 Int (Be32, Image_Slot (F_Pixel_Bytes)), Zeros_Of (4), Again_Of (Be16, Image_Slot (F_Width)),
                 Again_Of (Be16, Image_Slot (F_Height)), Again_Of (Be16, Image_Slot (F_Depth)), Zeros_Of (4)]),
        when Image_Gap => Pack ([Int (Be32, Image_Slot (F_Unknown40)), Int (Be16, Image_Slot (F_Unknown44))]),
        when Image_Padded_Gap =>
          Pack ([Int (Be32, Image_Slot (F_Unknown40)), Int (Be16, Image_Slot (F_Unknown44)),
                 Int (Be16, Image_Slot (F_Unknown46))]),
        when Png_Head =>
          Pack ([Int (Be32, Picture_Slot (F_Width)), Int (Be32, Picture_Slot (F_Height)),
                 Int (Byte, Picture_Slot (F_Bit_Depth)), Int (Byte, Picture_Slot (F_Colour_Type)),
                 Int (Byte, Picture_Slot (F_Compression)), Int (Byte, Picture_Slot (F_Filter)),
                 Int (Byte, Picture_Slot (F_Interlace))]),
        when Mng_Head =>
          Pack ([Int (Be32, Picture_Slot (F_Width)), Int (Be32, Picture_Slot (F_Height)),
                 Int (Be32, Picture_Slot (F_Ticks_Per_Second)), Int (Be32, Picture_Slot (F_Layer_Count)),
                 Int (Be32, Picture_Slot (F_Frame_Count)), Int (Be32, Picture_Slot (F_Play_Time)),
                 Int (Be32, Picture_Slot (F_Simplicity_Profile))]),
        when Code_Head =>
          Pack ([Int (Le32, Code_Slot (F_Unknown0)), Int (Be32, Code_Slot (F_Architecture)),
                 Int (Le32, Code_Slot (F_Table_At)), Int (Le32, Code_Slot (F_Unknown12)),
                 Int (Le32, Code_Slot (F_Unknown16)), Magic_Of (Code_Magic)]),
        when Code_Words => Pack ([Int (Le32, Code_Slot (F_Unknown24)), Int (Le32, Code_Slot (F_Unknown28))]),
        when Code_Region_Bytes => Pack ([Rest_Of (Code_Region_Slot (F_Bytes))]),
        when Code_Import_Head => Pack ([Int (Le16, Code_Import_Slot (F_Id)), Int (Le16, Code_Import_Slot (F_Group))]),
        when Code_Fixup =>
          Pack ([Int (Le16, Code_Fixup_Slot (F_Kind)), Int (Le16, Code_Fixup_Slot (F_Region)),
                 Int (Le32, Code_Fixup_Slot (F_Offset)), Int (Le32, Code_Fixup_Slot (F_Addend))]),
        when Print =>
          Pack ([Int (Le32, Print_Slot (F_Zero0)), Int (Le32, Print_Slot (F_Unknown4)),
                 Int (Le32, Print_Slot (F_Unknown8)), Int (Le32, Print_Slot (F_Unknown12)),
                 Int (Le32, Print_Slot (F_Zero16)), Int (Le16, Print_Slot (F_Printable_Height_Pixels)),
                 Int (Le16, Print_Slot (F_Printable_Width_Pixels)), Int (Le32, Print_Slot (F_Zero24)),
                 Int (Le16, Print_Slot (F_Printable_Height_Points)), Int (Le16, Print_Slot (F_Printable_Width_Points)),
                 Int (Le32, Print_Slot (F_Pixels_Per_Point)), Int (Le32, Print_Slot (F_Unknown36)),
                 Int (Be32, Print_Slot (F_Unknown40)), Int (Be32, Print_Slot (F_Unknown44)), Zeros_Of (Print_Zeros_48),
                 Int (Le32, Print_Slot (F_Unknown76)), Int (Le32, Print_Slot (F_Unknown80)),
                 Int (Le32, Print_Slot (F_Unknown84)), Int (Le32, Print_Slot (F_Unknown88)),
                 Int (Le32, Print_Slot (F_Margin_Top)), Int (Le32, Print_Slot (F_Margin_Left)),
                 Int (Le32, Print_Slot (F_Margin_Bottom)), Int (Le32, Print_Slot (F_Margin_Right)),
                 Int (Le32, Print_Slot (F_Unknown108)), Int (Le16, Print_Slot (F_Printable_Height_Points_Again)),
                 Int (Le16, Print_Slot (F_Printable_Width_Points_Again)), Int (Le32, Print_Slot (F_Half116)),
                 Zeros_Of (Print_Zeros_120), Many (T_Word, Print_Slot (F_Extra), Until_End, Word32)]),
        when Metafile_Head =>
          Pack ([Int (Le32, Metafile_Slot (F_Bounds_Left)), Int (Le32, Metafile_Slot (F_Bounds_Top)),
                 Int (Le32, Metafile_Slot (F_Bounds_Right)), Int (Le32, Metafile_Slot (F_Bounds_Bottom)),
                 Int (Le32, Metafile_Slot (F_Frame_Left)), Int (Le32, Metafile_Slot (F_Frame_Top)),
                 Int (Le32, Metafile_Slot (F_Frame_Right)), Int (Le32, Metafile_Slot (F_Frame_Bottom)),
                 Magic_Of (Emf_Magic), Int (Le32, Metafile_Slot (F_Version)),
                 Int (Le32, Metafile_Slot (F_File_Bytes)), Unmarked (Int (Le32, Metafile_Slot (F_Record_Count))),
                 Unmarked (Int (Le16, Metafile_Slot (F_Handle_Count))), Zeros_Of (2),
                 Int (Le32, Metafile_Slot (F_Description_Length)), Int (Le32, Metafile_Slot (F_Description_Offset)),
                 Int (Le32, Metafile_Slot (F_Palette_Entries)), Int (Le32, Metafile_Slot (F_Device_Width)),
                 Int (Le32, Metafile_Slot (F_Device_Height)), Int (Le32, Metafile_Slot (F_Device_Width_Mm)),
                 Int (Le32, Metafile_Slot (F_Device_Height_Mm))]),
        when Text_Record =>
          Pack ([Int (Be32, Text_Record_Slot (F_Unknown0)), Int (Be32, Text_Record_Slot (F_Unknown4)),
                 Int (Be32, Text_Record_Slot (F_Unknown8)), Int (Be16, Text_Record_Slot (F_Top)),
                 Int (Be16, Text_Record_Slot (F_Left)), Int (Be16, Text_Record_Slot (F_Bottom)),
                 Int (Be16, Text_Record_Slot (F_Right)), Int (Be32, Text_Record_Slot (F_Unknown20)),
                 Int (Be32, Text_Record_Slot (F_Unknown24)), Int (Be32, Text_Record_Slot (F_Unknown28)),
                 Int (Be32, Text_Record_Slot (F_Unknown32)), Int (Be32, Text_Record_Slot (F_Zero36)),
                 Int (Be32, Text_Record_Slot (F_Background)), Int (Be32, Text_Record_Slot (F_Unknown44)),
                 Int (Be32, Text_Record_Slot (F_Unknown48)), Int (Be32, Text_Record_Slot (F_Unknown52)),
                 Int (Be32, Text_Record_Slot (F_Unknown56)), Int (Be32, Text_Record_Slot (F_Unknown60)),
                 Int (Be32, Text_Record_Slot (F_Unknown64)), Int (Be32, Text_Record_Slot (F_Unknown68)),
                 Many (T_Text, Text_Record_Slot (F_Runs), Until_End, Counted_Text)]),
        when Element_Pascal => Pack ([Pascal_Of (Text_Slot (F_Text))]),
        when Element_Counted => Pack ([Counted_Of (Text_Slot (F_Text))]),
        when Element_Word => Pack ([Int (Be32, Word_Slot (F_Value))]),
        when Element_Half => Pack ([Int (Be16, Word_Slot (F_Value))]),
        when Element_Little => Pack ([Int (Le16, Word_Slot (F_Value))]),
        when Element_Font =>
          Pack ([Int (Be32, Font_Slot (F_Name_Offset)), Int (Be16, Font_Slot (F_Size)),
                 Int (Byte, Font_Slot (F_Flags)), Int (Byte, Font_Slot (F_Style)), Int (Be16, Font_Slot (F_Weight)),
                 Int (Be16, Font_Slot (F_Resolved_Size)), Int (Be16, Font_Slot (F_Metric_A)),
                 Int (Be16, Font_Slot (F_Metric_B))]),
        when Element_Record =>
          Pack ([Int (Be32, Number_Record_Slot (F_Word)), Int (Be32, Number_Record_Slot (F_Second)),
                 Int (Byte, Number_Record_Slot (F_Byte))]),
        when Element_Scope_Word =>
          Pack ([Int (Byte, Number_Record_Slot (F_Byte)), Int (Be32, Number_Record_Slot (F_Word))]),
        when Element_Scope_Close => Pack ([Int (Byte, Number_Record_Slot (F_Byte))]),
        when Element_Byte => Pack ([Int (Byte, Word_Slot (F_Value))]),
        when Element_Little_Word => Pack ([Int (Le32, Word_Slot (F_Value))]),
        when Directory_Head =>
          Pack ([Int (Be32, Directory_Slot (F_Unknown0)), Magic_Of (Directory_Magic),
                 Int (Be32, Directory_Slot (F_Version)), Int (Be32, Directory_Slot (F_Unknown12)),
                 Int (Be32, Directory_Slot (F_Unknown16))]),
        when Element_Directory_Entry =>
          Pack ([Int (Be32, Directory_Entry_Slot (F_Id)), Int (Be32, Directory_Entry_Slot (F_Kind)),
                 Int (Be32, Directory_Entry_Slot (F_Version)), Int (Be32, Directory_Entry_Slot (F_Unknown12)),
                 Int (Be32, Directory_Entry_Slot (F_Unknown16)), Int (Be32, Directory_Entry_Slot (F_Unknown20)),
                 Int (Be32, Directory_Entry_Slot (F_Unknown24)), Int (Be32, Directory_Entry_Slot (F_Unknown28)),
                 Pascal_Of (Directory_Entry_Slot (F_Name))]),
        when Tail_Rest => Pack ([]));
   end Fields;

end Lw.Declared_Layouts;
