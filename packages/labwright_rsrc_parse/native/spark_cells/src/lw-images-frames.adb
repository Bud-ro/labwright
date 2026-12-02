package body Lw.Images.Frames is

   procedure Header (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes; At_Offset : Offset) is
   begin
      Lemma_Header_Unfold (S, Pool, R, X, At_Offset);
      Lemma_Leaf_Size (S, Part (S, R, Format_Version));
      Lemma_Encodes_Frame (S, Pool, Part (S, R, Format_Version), X, Y, At_Offset + Format_Version_At);
      Lemma_Leaf_Size (S, Part (S, R, File_Type));
      Lemma_Encodes_Frame (S, Pool, Part (S, R, File_Type), X, Y, At_Offset + File_Type_At);
      Lemma_Leaf_Size (S, Part (S, R, Creator));
      Lemma_Encodes_Frame (S, Pool, Part (S, R, Creator), X, Y, At_Offset + Creator_At);
      Lemma_Header_Fold (S, Pool, R, Y, At_Offset);
   end Header;

   procedure Copy (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) is
   begin
      if Stored_Copy (S, R) then
         Lemma_Leaf_Size (S, Part (S, R, Info_Header));
         Lemma_Encodes_Frame (S, Pool, Part (S, R, Info_Header), X, Y, Info_At (S, R));
      else
         Header (S, Pool, R, X, Y, Info_At (S, R));
      end if;
   end Copy;

   procedure Section (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes; J : Offset) with
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then J in 0 .. Section_Count (S, R) - 1
       and then Section_Image (S, Pool, R, X, J)
       and then X'Length = Y'Length
       and then Data_At (S, R, J) <= Data_At (S, R, J + 1)
       and then Data_At (S, R, J + 1) <= X'Length
       and then Agree (X, Y, Data_At (S, R, J), Data_At (S, R, J + 1)),
     Post => Section_Image (S, Pool, R, Y, J);

   procedure Section (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes; J : Offset) is
   begin
      Lemma_Section_Unfold (S, Pool, R, X, J);
      Lemma_Encodes_Frame
        (S, Pool, Field (S, R, Order_Of (S, R, Data_Order, J), Content), X, Y, Data_At (S, R, J) + Word_Size);
      Lemma_Section_Fold (S, Pool, R, Y, J);
   end Section;

   procedure Sections (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes; Upto : Offset; Hi : Offset) is
   begin
      for J in 0 .. Upto - 1 loop
         Lemma_Data_Step (S, R, J);
         pragma Assert (Data_At (S, R, J + 1) <= Hi);
         Section (S, Pool, R, X, Y, J);
         pragma Loop_Invariant (for all U in 0 .. J => Section_Image (S, Pool, R, Y, U));
      end loop;
   end Sections;

   procedure Info (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) is
   begin
      Lemma_Info_Unfold (S, Pool, R, X);
      Lemma_Leaf_Size (S, Part (S, R, Reserved_0));
      Lemma_Encodes_Frame (S, Pool, Part (S, R, Reserved_0), X, Y, Info_At (S, R) + Reserved_0_At);
      Lemma_Leaf_Size (S, Part (S, R, Reserved_1));
      Lemma_Encodes_Frame (S, Pool, Part (S, R, Reserved_1), X, Y, Info_At (S, R) + Reserved_1_At);
      Lemma_Leaf_Size (S, Part (S, R, Reserved_2));
      Lemma_Encodes_Frame (S, Pool, Part (S, R, Reserved_2), X, Y, Info_At (S, R) + Reserved_2_At);
      Lemma_Info_Fold (S, Pool, R, Y);
   end Info;

   procedure Entries (S : Store; R : Position; X : Bytes; Y : Bytes; Upto : Offset) is
   begin
      for Bk in 0 .. Upto - 1 loop
         Lemma_Entry_Unfold (S, R, X, Bk);
         Lemma_Entry_Fold (S, R, Y, Bk);
         pragma Loop_Invariant (for all U in 0 .. Bk => Entry_Image (S, R, Y, U));
      end loop;
   end Entries;

   procedure Slots (S : Store; R : Position; X : Bytes; Y : Bytes; Upto : Offset) is
   begin
      for K in 0 .. Upto - 1 loop
         Lemma_Slot_Unfold (S, R, X, K);
         Lw.Descriptors.Lemma_Frame (Descriptor_Of (S, R, K), X, Y, Info_At (S, R) + Descriptor_Rel (S, R, K));
         Lemma_Slot_Fold (S, R, Y, K);
         pragma Loop_Invariant (for all U in 0 .. K => Slot_Image (S, R, Y, U));
      end loop;
   end Slots;

   procedure Names (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes; Upto : Offset; Hi : Offset) is
   begin
      for J in 0 .. Upto - 1 loop
         Lemma_Name_Step (S, R, J);
         Lemma_Name_Unfold (S, Pool, R, X, J);
         pragma Assert (Name_At (S, R, J + 1) <= Hi - Table_At (S, R));
         if Named (S, R, Order_Of (S, R, Name_Order, J)) then
            Lemma_Leaf_Size (S, Field (S, R, Order_Of (S, R, Name_Order, J), Name));
            Lemma_Encodes_Frame
              (S,
               Pool,
               Field (S, R, Order_Of (S, R, Name_Order, J), Name),
               X,
               Y,
               Sat (Table_At (S, R), Name_At (S, R, J)));
         end if;
         Lemma_Name_Fold (S, Pool, R, Y, J);
         pragma Loop_Invariant (for all U in 0 .. J => Name_Image (S, Pool, R, Y, U));
      end loop;
   end Names;

   procedure Data_Area (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) is
   begin
      Lemma_Data_Unfold (S, Pool, R, X);
      Sections (S, Pool, R, X, Y, Section_Count (S, R), Info_At (S, R));
      Lemma_Data_Fold (S, Pool, R, Y);
   end Data_Area;

   procedure Entries_Area (S : Store; R : Position; X : Bytes; Y : Bytes) is
   begin
      Lemma_Entries_Unfold (S, R, X);
      Entries (S, R, X, Y, Block_Count (S, R));
      Lemma_Entries_Fold (S, R, Y);
   end Entries_Area;

   procedure Descriptors_Area (S : Store; R : Position; X : Bytes; Y : Bytes) is
   begin
      Lemma_Descriptors_Unfold (S, R, X);
      Slots (S, R, X, Y, Section_Count (S, R));
      Lemma_Descriptors_Fold (S, R, Y);
   end Descriptors_Area;

   procedure Names_Area (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) is
   begin
      Lemma_Names_Unfold (S, Pool, R, X);
      Names (S, Pool, R, X, Y, Section_Count (S, R), Names_End (S, R));
      Lemma_Names_Fold (S, Pool, R, Y);
   end Names_Area;

   procedure Trailer_Area (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) is
   begin
      Lemma_Layout (S, R);
      Lemma_Encodes_Frame (S, Pool, Part (S, R, Trailer), X, Y, Names_End (S, R));
   end Trailer_Area;

   procedure Bodies (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) is
   begin
      Lemma_Layout (S, R);
      Data_Area (S, Pool, R, X, Y);
      Names_Area (S, Pool, R, X, Y);
      Trailer_Area (S, Pool, R, X, Y);
   end Bodies;

   procedure Table (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) is
   begin
      Lemma_Layout (S, R);
      Info (S, Pool, R, X, Y);
      Entries_Area (S, R, X, Y);
      Descriptors_Area (S, R, X, Y);
   end Table;

   procedure Whole (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) is
   begin
      Lemma_Layout (S, R);
      pragma Assert (Agree (X, Y, 0, X'Length));
      Header (S, Pool, R, X, Y, 0);
      Copy (S, Pool, R, X, Y);
      Bodies (S, Pool, R, X, Y);
      Table (S, Pool, R, X, Y);
   end Whole;

end Lw.Images.Frames;
