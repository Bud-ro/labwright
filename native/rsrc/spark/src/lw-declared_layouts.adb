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
        when Text_Pascal => Pack ([Pascal_Of (3), Rest_Of (7)]),
        when Text_Counted => Pack ([Counted_Of (3), Slack_Of (6), Rest_Of (7)]),
        when Text_Path => Pack ([Magic_Of (Path_Magic), Tail_Of (Be32), Int (Be16, 2), Many (T_Text, 4, Prefix, Pascal_Text, Be16),
           Rest_Of (7)]),
        when Text_List => Pack ([Many (T_Text, 4, Prefix, Pascal_Text), Rest_Of (7)]),
        when Text_Symbols => Pack ([Many (T_Text, 4, Prefix, Counted_Text, Per => Pair), Rest_Of (7)]),
        when Text_Slots => Pack ([Many (T_Text, 4, Prefix, Pascal_Text, Stride => Slot_Len), Rest_Of (7)]),
        when Text_Counted_List => Pack ([Many (T_Text, 4, Until_End, Counted_Text), Rest_Of (7)]),
        when Number_Words => Pack ([Many (T_Word, 3, Fit, Word32), Rest_Of (5)]),
        when Number_Cout => Pack ([Many (T_Word, 3, Fixed, Word32, Len => Cout_Words), Rest_Of (5)]),
        when Number_Counted => Pack ([Many (T_Word, 3, Prefix, Word32), Rest_Of (5)]),
        when Number_Halves => Pack ([Many (T_Word, 3, Until_End, Half_Word), Rest_Of (5)]),
        when Number_Little => Pack ([Many (T_Word, 3, Prefix, Little_Half, Le16), Rest_Of (5)]),
        when Number_Records => Pack ([Many (T_Number_Record, 4, Prefix, Number_Triple), Rest_Of (5)]),
        when Number_Zeros => Pack ([Slack_Of (2), Rest_Of (5)]),
        when Number_Bytes => Pack ([Many (T_Word, 3, Until_End, Byte_Word), Rest_Of (5)]),
        when Number_Little_Words => Pack ([Many (T_Word, 3, Fit, Little_Word), Rest_Of (5)]),
        when Digest_Plain => Pack ([Span_Of (3, Digest_Len), Maybe_Of (4, Digest_Len), Maybe_Of (5, Digest_Len), Rest_Of (6)]),
        when Digest_Versioned => Pack ([Int (Le32, 2), Span_Of (3, Digest_Len), Maybe_Of (4, Digest_Len), Maybe_Of (5, Digest_Len),
           Rest_Of (6)]),
        when Version_Record => Pack ([Int (Be32, 1), Int (Be16, 2), Pascal_Of (4), Pascal_Of (5), Rest_Of (6)]),
        when Save_Record => Pack ([Int (Be32, 1), Int (Be32, 2), Int (Be32, 3), Int (Be32, 4), Int (Be16, 10), Int (Be16, 11), Int (Be16, 12),
           Int (Be16, 13), Int (Be32, 5), Int (Be32, 6), Int (Be16, 14), Int (Be16, 15), Int (Be32, 7),
           Int (Be32, 18), Int (Be32, 19), Int (Be32, 20), Span_Of (21, 16), Int (Be32, 8), Int (Be32, 9), Int (Be16, 16),
           Int (Be16, 17), Span_Of (22, 16), Maybe_Of (23, Digest_Len)]),
        when Save_Words => Pack ([Int (Be32, 25), Int (Be32, 26)]),
        when Save_Guid => Pack ([Int (Be32, 25), Int (Be32, 26), Span_Of (29, Digest_Len)]),
        when Save_Guid_Byte => Pack ([Int (Be32, 25), Int (Be32, 26), Span_Of (29, Digest_Len), Int (Byte, 27)]),
        when Save_Guid_Words => Pack ([Int (Be32, 25), Int (Be32, 26), Span_Of (29, Digest_Len), Int (Be32, 27), Int (Be32, 28)]),
        when Save_Digest => Pack ([Int (Be32, 25), Int (Be32, 26), Span_Of (29, Digest_Len), Int (Be32, 27), Int (Be32, 28),
           Span_Of (30, Digest_Len)]),
        when Save_Other => Pack ([Rest_Of (31)]),
        when History => Pack ([Int (Be32, 1), Int (Be32, 2), Int (Be32, 3), Int (Be32, 4), Int (Be32, 11), Int (Be16, 7), Int (Be16, 8),
           Int (Be16, 9), Int (Be16, 10), Int (Be32, 5), Int (Be32, 6), Int (Be32, 12)]),
        when Font_Head => Pack ([Int (Be16, 1), Int (Be16, 2), Int (Be16, 3), Many (T_Font, 5, Prefix, Font, Be16)]),
        when Icon_Image => Pack ([Rest_Of (2)]),
        when Image_Short => Pack ([Zeros_Of (4), Int (Be16, 2), Int (Be16, 3), Int (Be16, 4), Span_Of (13, 6)]),
        when Image_Long => Pack ([Zeros_Of (4), Int (Be16, 2), Int (Be16, 3), Int (Be16, 4), Zeros_Of (Image_Zero10), Int (Be32, 8),
           Int (Be16, 5), Int (Be32, 9), Int (Be32, 6), Zeros_Of (4),
           Again_Of (Be16, 2), Again_Of (Be16, 3), Again_Of (Be16, 4), Zeros_Of (4)]),
        when Image_Gap => Pack ([Int (Be32, 10), Int (Be16, 11)]),
        when Image_Padded_Gap => Pack ([Int (Be32, 10), Int (Be16, 11), Int (Be16, 12)]),
        when Png_Head => Pack ([Int (Be32, 2), Int (Be32, 3), Int (Byte, 9), Int (Byte, 10), Int (Byte, 11), Int (Byte, 12),
           Int (Byte, 13)]),
        when Mng_Head => Pack ([Int (Be32, 2), Int (Be32, 3), Int (Be32, 4), Int (Be32, 5), Int (Be32, 6), Int (Be32, 7), Int (Be32, 8)]),
        when Code_Head => Pack ([Int (Le32, 3), Int (Be32, 2), Int (Le32, 4), Int (Le32, 5), Int (Le32, 6), Magic_Of (Code_Magic)]),
        when Code_Words => Pack ([Int (Le32, 7), Int (Le32, 8)]),
        when Code_Region_Bytes => Pack ([Rest_Of (Region_Bytes_Slot)]),
        when Code_Import_Head => Pack ([Int (Le16, 0), Int (Le16, 1)]),
        when Code_Fixup => Pack ([Int (Le16, 0), Int (Le16, 1), Int (Le32, 2), Int (Le32, 3)]),
        when Print => Pack ([Int (Le32, 1), Int (Le32, 2), Int (Le32, 17), Int (Le32, 18), Int (Le32, 3), Int (Le16, 11),
           Int (Le16, 12), Int (Le32, 4), Int (Le16, 13), Int (Le16, 14), Int (Le32, 5), Int (Le32, 19), Int (Be32, 20),
           Int (Be32, 21), Zeros_Of (Print_Zeros_48), Int (Le32, 22), Int (Le32, 23), Int (Le32, 24), Int (Le32, 25),
           Int (Le32, 6), Int (Le32, 7), Int (Le32, 8), Int (Le32, 9), Int (Le32, 26), Int (Le16, 15), Int (Le16, 16),
           Int (Le32, 10), Zeros_Of (Print_Zeros_120), Many (T_Word, 27, Until_End, Word32)]),
        when Metafile_Head => Pack ([Int (Le32, 1), Int (Le32, 2), Int (Le32, 3), Int (Le32, 4), Int (Le32, 5), Int (Le32, 6), Int (Le32, 7),
           Int (Le32, 8), Magic_Of (Emf_Magic), Int (Le32, 9), Int (Le32, 10), Unmarked (Int (Le32, 11)), Unmarked (Int (Le16, 12)),
           Zeros_Of (2), Int (Le32, 14), Int (Le32, 15), Int (Le32, 16), Int (Le32, 17), Int (Le32, 18),
           Int (Le32, 19), Int (Le32, 20)]),
        when Text_Record => Pack ([Int (Be32, 8), Int (Be32, 9), Int (Be32, 1), Int (Be16, 4), Int (Be16, 5), Int (Be16, 6),
           Int (Be16, 7), Int (Be32, 10), Int (Be32, 11), Int (Be32, 12), Int (Be32, 13), Int (Be32, 3), Int (Be32, 2),
           Int (Be32, 14), Int (Be32, 15), Int (Be32, 16), Int (Be32, 17), Int (Be32, 18), Int (Be32, 19), Int (Be32, 20),
           Many (T_Text, 21, Until_End, Counted_Text)]),
        when Element_Pascal => Pack ([Pascal_Of (Value_Slot)]),
        when Element_Counted => Pack ([Counted_Of (Value_Slot)]),
        when Element_Word => Pack ([Int (Be32, Value_Slot)]),
        when Element_Half => Pack ([Int (Be16, Value_Slot)]),
        when Element_Little => Pack ([Int (Le16, Value_Slot)]),
        when Element_Font => Pack ([Int (Be32, 0), Int (Be16, 1), Int (Byte, 2), Int (Byte, 3), Int (Be16, 4), Int (Be16, 5), Int (Be16, 6),
           Int (Be16, 7)]),
        when Element_Record => Pack ([Int (Be32, 0), Int (Be32, 1), Int (Byte, 2)]),
        when Element_Scope_Word => Pack ([Int (Byte, 2), Int (Be32, 0)]),
        when Element_Scope_Close => Pack ([Int (Byte, 2)]),
        when Element_Byte => Pack ([Int (Byte, Value_Slot)]),
        when Element_Little_Word => Pack ([Int (Le32, Value_Slot)]),
        when Tail_Rest => Pack ([]));
   end Fields;

end Lw.Declared_Layouts;
