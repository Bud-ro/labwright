package body Lw.Images.Read_Back is

   procedure Lemma_Int_Read_Back (S : Store; Pool : Bytes; I : Position; B : Bytes; At_Offset : Offset) is
   begin
      Lemma_Leaf_Size (S, I);
      Lemma_Leaf_Bytes (S, Pool, I);
      pragma Assert (Word_Image (S (I).A, B, At_Offset));
      Lemma_Word_Read_Back (S (I).A, B, At_Offset);
   end Lemma_Int_Read_Back;

   procedure Lemma_Image_Values (S : Store; Pool : Bytes; R : Position; B : Bytes) is
   begin
      Lemma_Layout (S, R);
      Lemma_Header_Unfold (S, Pool, R, B, 0);
      Lemma_Word_Read_Back (U32 (Info_At (S, R)), B, Info_Offset_At);
      Lemma_Int_Read_Back (S, Pool, Part (S, R, File_Type), B, File_Type_At);
      Lemma_Int_Read_Back (S, Pool, Part (S, R, Creator), B, Creator_At);
      Lemma_Info_Unfold (S, Pool, R, B);
      Lemma_Int_Read_Back (S, Pool, Part (S, R, Reserved_0), B, Info_At (S, R) + Reserved_0_At);
      Lemma_Int_Read_Back (S, Pool, Part (S, R, Reserved_1), B, Info_At (S, R) + Reserved_1_At);
      Lemma_Int_Read_Back (S, Pool, Part (S, R, Reserved_2), B, Info_At (S, R) + Reserved_2_At);
   end Lemma_Image_Values;

   procedure Lemma_Block_Values (S : Store; Pool : Bytes; R : Position; B : Bytes; Bk : Offset) is
   begin
      pragma Assert (Sound (S, Pool));
      Lemma_Entries_Unfold (S, R, B);
      Lemma_Entry_Unfold (S, R, B, Bk);
      Lemma_Word_Read_Back (S (Block_Cell (S, R, Bk)).A, B, Info_At (S, R) + Entry_Rel (Bk));
      Lemma_Word_Read_Back (S (Block_Cell (S, R, Bk)).B - 1, B, Info_At (S, R) + Entry_Rel (Bk) + Entry_Count_At);
   end Lemma_Block_Values;

   procedure Lemma_Section_Values (S : Store; Pool : Bytes; R : Position; B : Bytes; K : Offset) is
   begin
      pragma Assert (Sound (S, Pool));
      Lemma_Descriptors_Unfold (S, R, B);
      Lemma_Slot_Unfold (S, R, B, K);
      Lemma_Read_Back (Descriptor_Of (S, R, K), B, Info_At (S, R) + Descriptor_Rel (S, R, K));
   end Lemma_Section_Values;

   procedure Lemma_Body_Values (S : Store; Pool : Bytes; R : Position; B : Bytes; K : Offset) is
      J : constant Offset := Rank (S, R, Data_Order, K);
      C : constant Position := Field (S, R, K, Content);
   begin
      Lemma_Data_Unfold (S, Pool, R, B);
      Lemma_Section_Unfold (S, Pool, R, B, J);
      Lemma_Leaf_Size (S, C);
      Lemma_Leaf_Bytes (S, Pool, C);
      pragma Assert (Data_At (S, R, J) + Word_Size + Count (S (C)) <= B'Length);
      pragma Assert
        (for all T in 0 .. Count (S (C)) - 1 => B (Data_At (S, R, J) + Word_Size + T) = Pool (First (S (C)) + T));
      Lemma_Slot_Bounds (S, R, K);
      pragma Assert (Descriptor_Of (S, R, K).Sec_Rel = U32 (Data_At (S, R, J) - Header_Size));
      pragma Assert (Header_Size + Offset (Descriptor_Of (S, R, K).Sec_Rel) = Data_At (S, R, J));
   end Lemma_Body_Values;

end Lw.Images.Read_Back;
