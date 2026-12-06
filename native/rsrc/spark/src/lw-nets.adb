with Lw.Graph_Query;  use Lw.Graph_Query;
with Lw.Geometry;     use Lw.Geometry;
with Lw.Attach;       use Lw.Attach;
with Lw.Type_Reading; use Lw.Type_Reading;

package body Lw.Nets is

   Error_Flag : constant U32 := 1;
   Mix : constant U64 := 16#9E37_79B9_7F4A_7C15#;
   Low_Word : constant U64 := 2 ** 32;

   function Word_Of (V : I32) return U64 is (U64 (Big (V) mod 2 ** 32));

   function Hash (K : Meeting_Key) return U64 is
      H : U64 := U64 (K.Space);
   begin
      H := H * Mix + (if K.Shown then 1 else 0) + (if K.Box then 2 else 0);
      H := H * Mix + Word_Of (K.V0);
      H := H * Mix + Word_Of (K.V1);
      H := H * Mix + Word_Of (K.V2);
      H := H * Mix + Word_Of (K.V3);
      return H xor (H / Low_Word);
   end Hash;

   function Find (Parent : Lw.Words; I : Big) return Big with
     Pre  => I in 0 .. Parent'Length - 1,
     Post => Find'Result in 0 .. I
   is
      Root : Big := I;
   begin
      while Big (Parent (Root)) < Root loop
         pragma Loop_Invariant (Root in 0 .. I);
         pragma Loop_Variant (Decreases => Root);
         Root := Big (Parent (Root));
      end loop;
      return Root;
   end Find;

   procedure Union (Parent : in out Lw.Words; A : Big; B : Big) with
     Pre => A in 0 .. Parent'Length - 1 and then B in 0 .. Parent'Length - 1
   is
      Ra : constant Big := Find (Parent, A);
      Rb : constant Big := Find (Parent, B);
   begin
      if Ra < Rb then
         Parent (Rb) := U32 (Ra);
      elsif Rb < Ra then
         Parent (Ra) := U32 (Rb);
      end if;
   end Union;

   procedure Meet
     (Table : in out Meeting_Array; Parent : in out Lw.Words; Key : Meeting_Key; Wire : Big; Ok : in out Boolean)
   with
     Pre => Table'First = 0 and then Wire in 0 .. Parent'Length - 1
   is
      Room : constant Big := Table'Length;
      At_Slot : Big;
   begin
      if Room = 0 then
         Ok := False;
         return;
      end if;
      At_Slot := Big (Hash (Key) mod U64 (Room));
      for Probe in 1 .. Room loop
         pragma Loop_Invariant (At_Slot in 0 .. Room - 1);
         if not Table (At_Slot).Used then
            Table (At_Slot) := (Key => Key, Wire => U32 (Wire), Used => True);
            return;
         end if;
         if Table (At_Slot).Key = Key then
            if Big (Table (At_Slot).Wire) < Parent'Length then
               Union (Parent, Wire, Big (Table (At_Slot).Wire));
            end if;
            return;
         end if;
         At_Slot := (if At_Slot = Room - 1 then 0 else At_Slot + 1);
      end loop;
      Ok := False;
   end Meet;

   function Point_Key (Space : U32; Shown : Boolean; P : Point) return Meeting_Key is
     ((Space => Space, Shown => Shown, Box => False, V0 => P.X, V1 => P.Y, V2 => 0, V3 => 0));

   procedure Route_Meetings
     (Table : in out Meeting_Array; Parent : in out Lw.Words; P : Lw.Wire_Work.Path; Nodes : Path_Node_Array; Space : U32;
      Shown : Boolean; Wire : Big; Ok : in out Boolean)
   with
     Pre => Table'First = 0 and then Nodes'First = 0 and then Wire in 0 .. Parent'Length - 1
   is
      First : constant Big := Big (P.First);
      Count : constant Big := Big (P.Count);
      Last  : Boolean;
   begin
      if P.Kind = No_Path or else (P.Kind = Tree_Path and then P.Head_Walk and then P.Patched)
        or else First + Count > Nodes'Length
      then
         return;
      end if;
      for I in 0 .. Count - 1 loop
         Last := I + 1 = Count or else Nodes (First + I + 1).Starts_Run;
         if Nodes (First + I).Starts_Run or else I = 0 or else Last or else Nodes (First + I).Shape /= 0 then
            Meet (Table, Parent, Point_Key (Space, Shown, Nodes (First + I).P), Wire, Ok);
         end if;
      end loop;
   end Route_Meetings;

   function In_Ends (Ends : Wire_End_Row_Array; W : Wire_Row) return Boolean is
     (Big (W.Ends_First) + Big (W.Ends_Count) <= Ends'Length)
   with Pre => Ends'First = 0;

   procedure Head_Types
     (Objects : Object_Row_Array; Types : Type_Table; Pools : Pool_Table; Words : Word_Table;
      Ends    : Wire_End_Row_Array; Wires : in out Wire_Row_Array)
   with
     Pre => Objects'First = 0 and then Ends'First = 0 and then Wires'First = 0
   is
      H     : Big;
      Start : Big;
   begin
      for W in Wires'Range loop
         H := Big (Wires (W).Net);
         if H < Wires'Length then
            if Wires (H).Net_Type = None and then Wires (W).Type_Of /= None and then Says (Types, Wires (W).Type_Of) then
               Wires (H).Net_Type := Wires (W).Type_Of;
            end if;
            if In_Ends (Ends, Wires (W)) then
               Start := Big (Wires (W).Ends_First);
               for K in Start .. Start + Big (Wires (W).Ends_Count) - 1 loop
                  if Ends (K).Object /= None and then Big (Ends (K).Object) < Objects'Length
                    and then Error_Cluster (Types, Pools, Words, Objects (Big (Ends (K).Object)).Type_Of)
                  then
                     Wires (H).Net_Flags := Wires (H).Net_Flags or Error_Flag;
                  end if;
               end loop;
            end if;
         end if;
      end loop;
   end Head_Types;

   procedure Drive
     (Objects : Object_Row_Array; Attach_Of : U32_Array; Types : Type_Table; E : Wire_End_Row; Head : in out Wire_Row;
      Done    : out Boolean)
   with
     Pre => Objects'First = 0 and then Attach_Of'First = 0 and then Attach_Of'Length = Objects'Length
   is
      O : Object_Row;
      T : Maybe_Row;
   begin
      Done := False;
      if E.Object = None or else Big (E.Object) >= Objects'Length then
         return;
      end if;
      O := Objects (Big (E.Object));
      if O.Type_Of /= None and then Says (Types, O.Type_Of) then
         Head.Net_Type := O.Type_Of;
         Head.Net_Carries := 0;
         Done := True;
         return;
      end if;
      if Head.Net_Carries = 0 then
         T := Endpoint_Terminal (Objects, Attach_Of, Big (E.Object));
         Head.Net_Carries := (if O.Carries /= 0 or else T = No_Row then O.Carries else Objects (T).Carries);
      end if;
   end Drive;

   procedure Drivers
     (Objects : Object_Row_Array; Attach_Of : U32_Array; Types : Type_Table; Ends : Wire_End_Row_Array;
      Wires   : in out Wire_Row_Array)
   with
     Pre => Objects'First = 0 and then Attach_Of'First = 0 and then Attach_Of'Length = Objects'Length
       and then Ends'First = 0 and then Wires'First = 0
   is
      H     : Big;
      Start : Big;
      Done  : Boolean;
      Head  : Wire_Row;
   begin
      for W in Wires'Range loop
         H := Big (Wires (W).Net);
         if H < Wires'Length and then Wires (H).Net_Type = None then
            Head := Wires (H);
            if Wires (W).Source /= None then
               if Big (Wires (W).Source) < Ends'Length then
                  Drive (Objects, Attach_Of, Types, Ends (Big (Wires (W).Source)), Head, Done);
               end if;
            elsif In_Ends (Ends, Wires (W)) then
               Start := Big (Wires (W).Ends_First);
               for K in Start .. Start + Big (Wires (W).Ends_Count) - 1 loop
                  Drive (Objects, Attach_Of, Types, Ends (K), Head, Done);
                  exit when Done;
               end loop;
            end if;
            Wires (H) := Head;
         end if;
      end loop;
   end Drivers;

   procedure Join
     (Pool      : Bytes;
      Objects   : Object_Row_Array;
      Facts     : Facts_Array;
      Attach_Of : U32_Array;
      Predates  : Boolean;
      Types     : Type_Table;
      Pools     : Pool_Table;
      Words     : Word_Table;
      Paths     : Path_Array;
      Nodes     : Path_Node_Array;
      Visible   : Flag_Array;
      Ends      : Wire_End_Row_Array;
      Wires     : in out Wire_Row_Array;
      Parent    : in out Lw.Words;
      Table     : in out Meeting_Array;
      Ok        : out Boolean)
   is
      Space : U32;
      Box   : Maybe_Rect;
      Start : Big;
      Head  : Wire_Row;
   begin
      Ok := True;
      for W in Wires'Range loop
         Parent (W) := U32 (W);
      end loop;
      for K in Table'Range loop
         Table (K).Used := False;
      end loop;
      for W in Wires'Range loop
         Space := (if Visible (W) and then Big (Wires (W).Object) < Objects'Length
                   then Facts (Big (Wires (W).Object)).Range_Of else Wires (W).Frame);
         Route_Meetings (Table, Parent, Paths (W), Nodes, Space, Visible (W), W, Ok);
         if In_Ends (Ends, Wires (W)) then
            Start := Big (Wires (W).Ends_First);
            for K in Start .. Start + Big (Wires (W).Ends_Count) - 1 loop
               if Ends (K).Object /= None and then Big (Ends (K).Object) < Objects'Length then
                  Box := Attach_Rect (Pool, Objects, Facts, Attach_Of, Predates, Big (Ends (K).Object));
                  if Box.Known and then Positive_Box (Box.Box) then
                     Meet (Table, Parent,
                           (Space => Space, Shown => Visible (W), Box => True, V0 => Box.Box.Left, V1 => Box.Box.Top,
                            V2 => Box.Box.Right, V3 => Box.Box.Bottom), W, Ok);
                  end if;
               end if;
            end loop;
         end if;
         exit when not Ok;
      end loop;
      if not Ok then
         return;
      end if;
      for W in Wires'Range loop
         Wires (W).Net := U32 (Find (Parent, W));
      end loop;
      Head_Types (Objects, Types, Pools, Words, Ends, Wires);
      Drivers (Objects, Attach_Of, Types, Ends, Wires);
      for W in Wires'Range loop
         if Big (Wires (W).Net) < Wires'Length then
            Head := Wires (Big (Wires (W).Net));
            Wires (W).Net_Type := Head.Net_Type;
            Wires (W).Net_Carries := (if Head.Net_Type = None then Head.Net_Carries else 0);
            Wires (W).Net_Flags := Head.Net_Flags;
         end if;
      end loop;
   end Join;

end Lw.Nets;
