-- Allow recording completed visits directly from Add vet visit.
-- Apply after 2026-09-20_AlignStoredProcedures.sql, before deploying the updated app.
-- Existing household authorization, history, and active-only reminders are preserved.
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE dbo.AddVetVisit
    @UserID int, @HouseholdID int,
    @PetID int, @VisitDate date, @VisitTime time(0) = NULL, @IsAllDay bit = 0,
    @ClinicName nvarchar(200) = N'', @VeterinarianName nvarchar(150) = N'',
    @VisitReason nvarchar(500), @VisitType nvarchar(50), @Location nvarchar(400) = N'',
    @PhoneNumber nvarchar(50) = N'', @Status nvarchar(25) = N'Scheduled',
    @Notes nvarchar(max) = N'', @FollowUpDate date = NULL, @Cost decimal(10,2) = NULL,
    @IsEmergency bit = 0, @PreparationInstructions nvarchar(2000) = N'',
    @ReminderAt datetime2(0) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS
        (SELECT 1 FROM dbo.Pets p
         INNER JOIN dbo.HouseholdMembers hm
             ON hm.HouseholdID = p.HouseholdID AND hm.UserID = @UserID
            AND hm.Status = N'Active' AND hm.Role IN (N'Owner', N'Member')
         WHERE p.petID = @PetID AND p.HouseholdID = @HouseholdID)
       OR @Status NOT IN (N'Scheduled', N'Confirmed', N'Completed', N'Cancelled', N'Missed', N'Rescheduled')
       OR LTRIM(RTRIM(COALESCE(@ClinicName, N''))) = N''
       OR LTRIM(RTRIM(COALESCE(@VeterinarianName, N''))) = N''
       OR LTRIM(RTRIM(COALESCE(@VisitReason, N''))) = N''
       OR LTRIM(RTRIM(COALESCE(@VisitType, N''))) = N''
       OR (@FollowUpDate IS NOT NULL AND @FollowUpDate < @VisitDate)
       OR (@Cost IS NOT NULL AND @Cost < 0)
    BEGIN
        SELECT CAST(0 AS int) AS VetVisitID;
        RETURN;
    END;

    DECLARE @CombinedNotes nvarchar(max) = CASE
        WHEN LTRIM(RTRIM(COALESCE(@PreparationInstructions, N''))) = N''
            THEN LTRIM(RTRIM(COALESCE(@Notes, N'')))
        WHEN LTRIM(RTRIM(COALESCE(@Notes, N''))) = N''
            THEN LTRIM(RTRIM(@PreparationInstructions))
        ELSE CONCAT(LTRIM(RTRIM(@PreparationInstructions)), CHAR(13), CHAR(10), CHAR(13), CHAR(10), LTRIM(RTRIM(@Notes)))
    END;

    BEGIN TRANSACTION;

    INSERT dbo.VetVisits
        (PetID, VisitDate, VisitTime, IsAllDay, ClinicName, VeterinarianName,
         VisitReason, VisitType, Location, PhoneNumber, Status, Notes,
         FollowUpDate, Cost, IsEmergency, PreparationInstructions,
         CreatedAt, UpdatedAt, IsDeleted, CreatedByUserID)
    VALUES
        (@PetID, @VisitDate, CASE WHEN @IsAllDay = 1 THEN NULL ELSE @VisitTime END,
         @IsAllDay, LTRIM(RTRIM(COALESCE(@ClinicName, N''))),
         LTRIM(RTRIM(COALESCE(@VeterinarianName, N''))),
         LTRIM(RTRIM(@VisitReason)), LTRIM(RTRIM(@VisitType)),
         LTRIM(RTRIM(COALESCE(@Location, N''))),
         LTRIM(RTRIM(COALESCE(@PhoneNumber, N''))), @Status,
         @CombinedNotes, @FollowUpDate, @Cost, @IsEmergency, N'',
         SYSDATETIME(), SYSDATETIME(), 0, @UserID);

    DECLARE @VetVisitID int = CONVERT(int, SCOPE_IDENTITY());

    IF @ReminderAt IS NOT NULL AND @Status IN (N'Scheduled', N'Confirmed', N'Rescheduled')
    BEGIN
        INSERT dbo.VetVisitReminders (VetVisitID, ReminderAt, Status, CreatedAt, UpdatedAt)
        VALUES (@VetVisitID, @ReminderAt, N'Pending', SYSDATETIME(), SYSDATETIME());
    END;

    INSERT dbo.VetVisitHistory (VetVisitID, ChangeType, OldStatus, NewStatus, Details, ChangedAt, ChangedByUserID)
    VALUES (@VetVisitID, N'Created', NULL, @Status, N'Visit record created.', SYSDATETIME(), @UserID);

    COMMIT TRANSACTION;
    SELECT @VetVisitID AS VetVisitID;
END;
GO
