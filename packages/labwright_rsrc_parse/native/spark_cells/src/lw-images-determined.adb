package body Lw.Images.Determined is

   procedure Header_Agree (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes; At_Offset : Offset) with
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then X'Length = Y'Length
       and then Header_Image (S, Pool, R, X, At_Offset)
       and then Header_Image (S, Pool, R, Y, At_Offset),
     Post => Agree (X, Y, At_Offset, At_Offset + Header_Size);

   procedure Copy_Agree (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) with
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then X'Length = Y'Length
       and then Info_At (S, R) <= U32_Last
       and then Info_At (S, R) + Header_Size <= X'Length
       and then Copy_Image (S, Pool, R, X)
       and then Copy_Image (S, Pool, R, Y),
     Post => Agree (X, Y, Info_At (S, R), Info_At (S, R) + Header_Size);

   procedure Section_Agree (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes; J : Offset) with
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then J in 0 .. Section_Count (S, R) - 1
       and then X'Length = Y'Length
       and then Section_Image (S, Pool, R, X, J)
       and then Section_Image (S, Pool, R, Y, J),
     Post =>
       Data_At (S, R, J) <= Data_At (S, R, J + 1)
       and then Data_At (S, R, J + 1) <= X'Length
       and then Agree (X, Y, Data_At (S, R, J), Data_At (S, R, J + 1));

   procedure Info_Agree (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) with
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then X'Length = Y'Length
       and then Info_Image (S, Pool, R, X)
       and then Info_Image (S, Pool, R, Y),
     Post => Agree (X, Y, Info_At (S, R) + Header_Size, Info_At (S, R) + Entries_Rel);

   procedure Entry_Agree (S : Store; R : Position; X : Bytes; Y : Bytes; Bk : Offset) with
     Pre  =>
       Entries_Ready (S, R)
       and then Bk in 0 .. Block_Count (S, R) - 1
       and then X'Length = Y'Length
       and then Entry_Image (S, R, X, Bk)
       and then Entry_Image (S, R, Y, Bk),
     Post =>
       Info_At (S, R) + Entry_Rel (Bk + 1) <= X'Length
       and then Agree (X, Y, Info_At (S, R) + Entry_Rel (Bk), Info_At (S, R) + Entry_Rel (Bk + 1));

   procedure Slot_Agree (S : Store; R : Position; X : Bytes; Y : Bytes; K : Offset) with
     Pre  =>
       Descriptors_Ready (S, R)
       and then K in 0 .. Section_Count (S, R) - 1
       and then X'Length = Y'Length
       and then Slot_Image (S, R, X, K)
       and then Slot_Image (S, R, Y, K),
     Post =>
       Info_At (S, R) + Descriptor_Rel (S, R, K + 1) <= X'Length
       and then
         Agree (X, Y, Info_At (S, R) + Descriptor_Rel (S, R, K), Info_At (S, R) + Descriptor_Rel (S, R, K + 1));

   procedure Name_Agree (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes; J : Offset) with
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then J in 0 .. Section_Count (S, R) - 1
       and then Names_End (S, R) <= U32_Last
       and then Name_At (S, R, J) <= Name_At (S, R, Section_Count (S, R))
       and then Name_At (S, R, J + 1) <= Name_At (S, R, Section_Count (S, R))
       and then X'Length = Y'Length
       and then Names_End (S, R) <= X'Length
       and then Name_Image (S, Pool, R, X, J)
       and then Name_Image (S, Pool, R, Y, J),
     Post =>
       Name_At (S, R, J) <= Name_At (S, R, J + 1)
       and then Agree (X, Y, Table_At (S, R) + Name_At (S, R, J), Table_At (S, R) + Name_At (S, R, J + 1));

   procedure Header_Agree (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes; At_Offset : Offset) is
   begin
      Lemma_Header_Unfold (S, Pool, R, X, At_Offset);
      Lemma_Header_Unfold (S, Pool, R, Y, At_Offset);
      Lemma_Leaf_Size (S, Part (S, R, Format_Version));
      Lemma_Encodes_Unique (S, Pool, Part (S, R, Format_Version), X, Y, At_Offset + Format_Version_At);
      Lemma_Leaf_Size (S, Part (S, R, File_Type));
      Lemma_Encodes_Unique (S, Pool, Part (S, R, File_Type), X, Y, At_Offset + File_Type_At);
      Lemma_Leaf_Size (S, Part (S, R, Creator));
      Lemma_Encodes_Unique (S, Pool, Part (S, R, Creator), X, Y, At_Offset + Creator_At);
      pragma Assert (Agree (X, Y, At_Offset, At_Offset + Info_Offset_At));
   end Header_Agree;

   procedure Copy_Agree (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) is
   begin
      if Stored_Copy (S, R) then
         Lemma_Leaf_Size (S, Part (S, R, Info_Header));
         Lemma_Encodes_Unique (S, Pool, Part (S, R, Info_Header), X, Y, Info_At (S, R));
      else
         Header_Agree (S, Pool, R, X, Y, Info_At (S, R));
      end if;
   end Copy_Agree;

   procedure Section_Agree (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes; J : Offset) is
   begin
      Lemma_Section_Unfold (S, Pool, R, X, J);
      Lemma_Section_Unfold (S, Pool, R, Y, J);
      Lemma_Encodes_Unique
        (S, Pool, Field (S, R, Order_Of (S, R, Data_Order, J), Content), X, Y, Data_At (S, R, J) + Word_Size);
   end Section_Agree;

   procedure Info_Agree (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) is
   begin
      Lemma_Info_Unfold (S, Pool, R, X);
      Lemma_Info_Unfold (S, Pool, R, Y);
      Lemma_Leaf_Size (S, Part (S, R, Reserved_0));
      Lemma_Encodes_Unique (S, Pool, Part (S, R, Reserved_0), X, Y, Info_At (S, R) + Reserved_0_At);
      Lemma_Leaf_Size (S, Part (S, R, Reserved_1));
      Lemma_Encodes_Unique (S, Pool, Part (S, R, Reserved_1), X, Y, Info_At (S, R) + Reserved_1_At);
      Lemma_Leaf_Size (S, Part (S, R, Reserved_2));
      Lemma_Encodes_Unique (S, Pool, Part (S, R, Reserved_2), X, Y, Info_At (S, R) + Reserved_2_At);
   end Info_Agree;

   procedure Entry_Agree (S : Store; R : Position; X : Bytes; Y : Bytes; Bk : Offset) is
   begin
      Lemma_Entry_Unfold (S, R, X, Bk);
      Lemma_Entry_Unfold (S, R, Y, Bk);
   end Entry_Agree;

   procedure Slot_Agree (S : Store; R : Position; X : Bytes; Y : Bytes; K : Offset) is
   begin
      Lemma_Slot_Unfold (S, R, X, K);
      Lemma_Slot_Unfold (S, R, Y, K);
      Lw.Descriptors.Lemma_Unique (Descriptor_Of (S, R, K), X, Y, Info_At (S, R) + Descriptor_Rel (S, R, K));
   end Slot_Agree;

   procedure Name_Agree (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes; J : Offset) is
   begin
      Lemma_Name_Step (S, R, J);
      Lemma_Name_Unfold (S, Pool, R, X, J);
      Lemma_Name_Unfold (S, Pool, R, Y, J);
      if Named (S, R, Order_Of (S, R, Name_Order, J)) then
         Lemma_Leaf_Size (S, Field (S, R, Order_Of (S, R, Name_Order, J), Name));
         Lemma_Encodes_Unique
           (S, Pool, Field (S, R, Order_Of (S, R, Name_Order, J), Name), X, Y, Table_At (S, R) + Name_At (S, R, J));
      end if;
   end Name_Agree;

   procedure Data_Agree (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) with
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then Data_Placed (S, R)
       and then X'Length = Y'Length
       and then Data_Image (S, Pool, R, X)
       and then Data_Image (S, Pool, R, Y)
       and then Info_At (S, R) <= X'Length,
     Post => Agree (X, Y, Header_Size, Info_At (S, R));

   procedure Entries_Agree (S : Store; R : Position; X : Bytes; Y : Bytes) with
     Pre  =>
       Entries_Ready (S, R)
       and then X'Length = Y'Length
       and then Info_At (S, R) + Table_Rel (S, R) <= X'Length
       and then Entries_Image (S, R, X)
       and then Entries_Image (S, R, Y),
     Post => Agree (X, Y, Info_At (S, R) + Entries_Rel, Info_At (S, R) + Descriptor_Rel (S, R, 0));

   procedure Descriptors_Agree (S : Store; R : Position; X : Bytes; Y : Bytes) with
     Pre  =>
       Descriptors_Ready (S, R)
       and then X'Length = Y'Length
       and then Info_At (S, R) + Table_Rel (S, R) <= X'Length
       and then Descriptors_Image (S, R, X)
       and then Descriptors_Image (S, R, Y),
     Post => Agree (X, Y, Info_At (S, R) + Descriptor_Rel (S, R, 0), Info_At (S, R) + Table_Rel (S, R));

   procedure Names_Agree (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) with
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then Data_Placed (S, R)
       and then Names_Placed (S, R)
       and then X'Length = Y'Length
       and then X'Length = Image_End (S, R)
       and then Names_Image (S, Pool, R, X)
       and then Names_Image (S, Pool, R, Y),
     Post => Table_At (S, R) <= Names_End (S, R) and then Agree (X, Y, Table_At (S, R), Names_End (S, R));

   procedure Trailer_Agree (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) with
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then Data_Placed (S, R)
       and then Names_Placed (S, R)
       and then X'Length = Y'Length
       and then X'Length = Image_End (S, R)
       and then Trailer_Image (S, Pool, R, X)
       and then Trailer_Image (S, Pool, R, Y),
     Post => Agree (X, Y, Names_End (S, R), X'Length);

   procedure Data_Agree (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) is
   begin
      Lemma_Data_Unfold (S, Pool, R, X);
      Lemma_Data_Unfold (S, Pool, R, Y);
      Lemma_Data_First (S, R);
      for J in 0 .. Section_Count (S, R) - 1 loop
         Section_Agree (S, Pool, R, X, Y, J);
         Lemma_Agree_Join (X, Y, Header_Size, Data_At (S, R, J), Data_At (S, R, J + 1));
         pragma Loop_Invariant (Data_At (S, R, J + 1) <= Info_At (S, R));
         pragma Loop_Invariant (Agree (X, Y, Header_Size, Data_At (S, R, J + 1)));
      end loop;
   end Data_Agree;

   procedure Entries_Agree (S : Store; R : Position; X : Bytes; Y : Bytes) is
      Info : constant Offset := Info_At (S, R);
   begin
      Lemma_Entries_Unfold (S, R, X);
      Lemma_Entries_Unfold (S, R, Y);
      for Bk in 0 .. Block_Count (S, R) - 1 loop
         Entry_Agree (S, R, X, Y, Bk);
         Lemma_Agree_Join (X, Y, Info + Entries_Rel, Info + Entry_Rel (Bk), Info + Entry_Rel (Bk + 1));
         pragma Loop_Invariant (Agree (X, Y, Info + Entries_Rel, Info + Entry_Rel (Bk + 1)));
      end loop;
   end Entries_Agree;

   procedure Descriptors_Agree (S : Store; R : Position; X : Bytes; Y : Bytes) is
      Info : constant Offset := Info_At (S, R);
   begin
      Lemma_Descriptors_Unfold (S, R, X);
      Lemma_Descriptors_Unfold (S, R, Y);
      for K in 0 .. Section_Count (S, R) - 1 loop
         Slot_Agree (S, R, X, Y, K);
         Lemma_Agree_Join
           (X, Y, Info + Descriptor_Rel (S, R, 0), Info + Descriptor_Rel (S, R, K), Info + Descriptor_Rel (S, R, K + 1));
         pragma Loop_Invariant
           (Agree (X, Y, Info + Descriptor_Rel (S, R, 0), Info + Descriptor_Rel (S, R, K + 1)));
      end loop;
   end Descriptors_Agree;

   procedure Names_Agree (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) is
      Table : constant Offset := Table_At (S, R);
   begin
      Lemma_Layout (S, R);
      Lemma_Names_Unfold (S, Pool, R, X);
      Lemma_Names_Unfold (S, Pool, R, Y);
      Lemma_Name_First (S, R);
      for J in 0 .. Section_Count (S, R) - 1 loop
         pragma Assert (Name_At (S, R, J) <= Name_At (S, R, Section_Count (S, R)));
         pragma Assert (Name_At (S, R, J + 1) <= Name_At (S, R, Section_Count (S, R)));
         Name_Agree (S, Pool, R, X, Y, J);
         Lemma_Agree_Join (X, Y, Table, Table + Name_At (S, R, J), Table + Name_At (S, R, J + 1));
         pragma Loop_Invariant (Agree (X, Y, Table, Table + Name_At (S, R, J + 1)));
      end loop;
   end Names_Agree;

   procedure Trailer_Agree (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) is
   begin
      Lemma_Layout (S, R);
      Lemma_Encodes_Unique (S, Pool, Part (S, R, Trailer), X, Y, Names_End (S, R));
   end Trailer_Agree;

   procedure Lemma_Image_Determined (S : Store; Pool : Bytes; R : Position; X : Bytes; Y : Bytes) is
      Info : constant Offset := Info_At (S, R);
   begin
      Lemma_Layout (S, R);
      Header_Agree (S, Pool, R, X, Y, 0);
      Data_Agree (S, Pool, R, X, Y);
      Lemma_Agree_Join (X, Y, 0, Header_Size, Info);
      Copy_Agree (S, Pool, R, X, Y);
      Lemma_Agree_Join (X, Y, 0, Info, Info + Header_Size);
      Info_Agree (S, Pool, R, X, Y);
      Lemma_Agree_Join (X, Y, 0, Info + Header_Size, Info + Entries_Rel);
      Entries_Agree (S, R, X, Y);
      Lemma_Agree_Join (X, Y, 0, Info + Entries_Rel, Info + Descriptor_Rel (S, R, 0));
      Descriptors_Agree (S, R, X, Y);
      Lemma_Agree_Join (X, Y, 0, Info + Descriptor_Rel (S, R, 0), Info + Table_Rel (S, R));
      Names_Agree (S, Pool, R, X, Y);
      Lemma_Agree_Join (X, Y, 0, Table_At (S, R), Names_End (S, R));
      Trailer_Agree (S, Pool, R, X, Y);
      Lemma_Agree_Join (X, Y, 0, Names_End (S, R), X'Length);
   end Lemma_Image_Determined;

end Lw.Images.Determined;
